import SwiftUI
import ThermalCore
import UserNotifications

enum Page: String, CaseIterable {
    case controls = "Controls", history = "History", comfort = "Timer & alerts", device = "Device"
}

@MainActor
final class Controller: ObservableObject {
    @Published private(set) var devices: [Heater] = []
    @Published private(set) var selected: Heater?
    // reading and home drive the controls. Only reported values feed history,
    // diagnostics, alert detection, timer decisions and network validation.
    @Published private(set) var reading: Reading?
    private(set) var reported: Reading? { didSet { recordReading(); updatePresentation() } }
    private(set) var reportedHome: HomeState? { didSet { updatePresentation() } }
    private var pending: [Adjustment] = [] { didSet { updatePresentation() } }
    private var executing: UUID?
    private var syncTask: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?
    @Published private(set) var signedIn = false
    @Published private(set) var demo = false
    @Published private(set) var busy = false
    @Published private(set) var notice: String?
    @Published private(set) var warning: String?
    @Published private(set) var refreshing = false
    @Published private(set) var restoring = false
    @Published private(set) var failedRead = false
    @Published var page: Page = .controls
    @Published private(set) var samples: [Sample] = []
    @Published private(set) var home: HomeState?
    @Published private(set) var homeError: String?
    @Published private(set) var linked = false
    @Published private(set) var localEnd: Date?
    @Published var event: String?
    @Published private(set) var external: Double?
    @Published private(set) var sensorError: String?
    @Published private(set) var hasSensor = false
    @Published private(set) var sensorBusy = false
    @Published var windowAlert = false { didSet { savePreference("windowAlert", windowAlert) } }
    @Published var coldAlert = false { didSet { savePreference("coldAlert", coldAlert) } }
    @Published var showMenuTemperature = false { didSet { saveDisplayPreference("showMenu", showMenuTemperature) } }
    @Published var glow = false { didSet { saveDisplayPreference("glow", glow) } }
    @Published var fine = true { didSet { savePreference("fine", fine) } }
    private var history: History?
    private var sensor: ExternalSensor?
    private var sensorGeneration = 0
    private var lastSensor = Date.distantPast
    private var lastCold = Date.distantPast
    private var lastWindow = Date.distantPast
    private var link: HomeLink?
    private var homeNext = Date.distantPast
    private let homeAPI: HomeAPI
    private let homeStore = Keychain(account: "Dreo Home")
    private let production: Bool
    private let historyDirectory: URL?
    private var ticker: Timer?
    private var timerInFlight = false
    var pendingTimer: Bool { localEnd != nil || timerInFlight }
    private var preview = PreviewHeater()
    private var session: Session?
    private var saved = false
    private var restored = false
    private var nextPoll = Date.distantPast
    private var generation = 0
    private let service: HeaterService
    private let storage: SessionStore
    private let wait: (UInt64) async -> Void
    var region: String { session?.region ?? "" }
    var inUse: Bool { busy || refreshing || syncing }

    init(service: HeaterService = Cloud(), storage: SessionStore = Keychain(),
         production: Bool = false, homeAPI: HomeAPI = HomeAPI(), historyDirectory: URL? = nil,
         wait: @escaping (UInt64) async -> Void = { try? await Task.sleep(nanoseconds: $0) }) {
        self.production = production
        self.historyDirectory = historyDirectory
        self.homeAPI = homeAPI
        self.service = service
        self.storage = storage
        self.wait = wait
        if production {
            showMenuTemperature = UserDefaults.standard.bool(forKey: "showMenu")
            glow = UserDefaults.standard.bool(forKey: "glow")
        }
    }

    func restore() async {
        guard !restored, !signedIn, !busy else { return }
        restored = true
        if production {
            let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
                Task { @MainActor in await self?.tick() }
            }
            RunLoop.main.add(timer, forMode: .common)
            ticker = timer
        }
        let ticket = generation
        restoring = true
        defer { restoring = false }
        do {
            guard let prior = try await storage.restoreToken(), ticket == generation,
                  !signedIn, !busy else { return }
            restoring = false
            session = prior
            saved = true
            signedIn = true
            await discover()
        } catch {
            if ticket == generation && !signedIn { warning = "Couldn’t read the saved session. You can still sign in." }
        }
    }

    func login(email: String, password: String, remember: Bool, route: LoginRoute = .automatic) async {
        guard !inUse, !signedIn, !restoring else { return }
        notice = nil
        warning = nil
        busy = true
        do {
            let token = try await service.login(email: email.trimmingCharacters(in: .whitespacesAndNewlines), password: password, route: route)
            session = token
            signedIn = true
            do {
                if remember { try storage.save(token); saved = true }
                else { try storage.clear(); saved = false }
            } catch { warning = "Couldn’t update Keychain. Check saved sessions before leaving this Mac." }
            busy = false
            await discover()
        } catch { busy = false; failure(error) }
    }

    func startPreview() {
        guard !inUse, !signedIn else { return }
        demo = true
        signedIn = true
        preview = PreviewHeater(nativeFahrenheit: true)
        devices = [preview.device]
        selected = preview.device
        prepare(preview.device)
        reported = try? preview.read()
        failedRead = false
        notice = nil
        warning = nil
    }

    func leave() {
        generation += 1
        notice = nil
        warning = nil
        reset()
        if !demo {
            forgetHome()
            do { try storage.clear() }
            catch { warning = "Signed out here, but Keychain couldn’t remove the saved session." }
        }
        saved = false
        session = nil
        devices = []
        selected = nil
        reported = nil
        if demo {
            glow = production && UserDefaults.standard.bool(forKey: "glow")
            showMenuTemperature = production && UserDefaults.standard.bool(forKey: "showMenu")
        }
        demo = false
        signedIn = false
        busy = false
        refreshing = false
        failedRead = false
    }

    func discover() async {
        guard !inUse, let session else { return }
        let ticket = generation
        busy = true
        notice = nil
        do {
            let list = try await service.heaters(session)
            guard ticket == generation else { return }
            devices = list
            busy = false
            let current = list.first { $0.id == selected?.id }
            if let first = current ?? list.first { await choose(first) }
            else {
                let pending = pendingTimer
                reset(); selected = nil; reported = nil
                if pending { notify("Dreo no longer lists this heater. Mac timer cancelled. Check the heater now.") }
            }
        } catch {
            guard ticket == generation else { return }
            busy = false
            failedRead = true
            failure(error)
        }
    }

    func choose(_ device: Heater) async {
        guard !busy, !syncing, !demo, devices.contains(where: { $0.id == device.id }) else { return }
        if localEnd != nil && selected?.id != device.id { notice = "Cancel the Mac timer before switching heaters."; return }
        generation += 1
        pollTask?.cancel()
        pollTask = nil
        if selected?.id != device.id { reset(); prepare(device) }
        refreshing = false
        selected = device
        reported = nil
        notice = nil
        let ticket = generation
        await refresh()
        guard ticket == generation, production, saved, link == nil, device.isAtom,
              UserDefaults.standard.bool(forKey: "savedHome") else { return }
        do {
            if let token = try await homeStore.restoreToken(), ticket == generation, link == nil {
                await connectHome(savedToken: token)
            }
        } catch {
            if ticket == generation && link == nil { homeError = "Couldn’t restore the Dreo Home connection. Connect again." }
        }
    }

    func refresh(automatic: Bool = false) async {
        guard !inUse, let device = selected, signedIn else { return }
        if automatic && Date() < nextPoll { return }
        if demo {
            reported = try? preview.read()
            nextPoll = Date().addingTimeInterval(15)
            if !automatic { notice = nil }
            return
        }
        guard let session else { return }
        let ticket = generation
        refreshing = true
        let task = Task { await poll(device, session, automatic: automatic, ticket: ticket) }
        pollTask = task
        await task.value
        if ticket == generation { pollTask = nil; refreshing = false }
    }

    private func poll(_ device: Heater, _ session: Session, automatic: Bool, ticket: Int) async {
        guard ticket == generation else { return }
        do {
            let latest = try await service.read(device, session)
            guard ticket == generation else { return }
            reported = latest
            if !automatic || failedRead { notice = nil }
            failedRead = false
            nextPoll = Date().addingTimeInterval(15)
            if let link, !automatic || Date() >= homeNext { await refreshHome(link, ticket: ticket) }
        } catch {
            guard ticket == generation else { return }
            failedRead = true
            failure(error)
        }
    }

    private func failure(_ error: Error) {
        nextPoll = Date().addingTimeInterval(60)
        if let e = error as? CloudError, e == .session {
            let pending = pendingTimer
            leave()
            if pending {
                warning = "Mac timer cancelled because the session expired. Check the heater now."
                if let warning { notify(warning); notice = warning; return }
            }
        }
        notice = (error as? CloudError)?.errorDescription ?? "Couldn’t complete this request. Refresh and try again."
    }

}

extension Controller {
    var syncing: Bool { !pending.isEmpty }
    var changingPower: Bool { pending.contains { $0.setting == .power } }
    var changingLock: Bool { pending.contains { $0.setting == .toggle("childlock_switch") } }
    var changingTimer: Bool { pending.contains { $0.setting == .timer } }

    /// Never publish a guess as an observation. Even when an old read finishes
    /// mid-click, the most recent choice for each field stays on screen.
    private func updatePresentation() {
        var state = reported
        var extras = reportedHome
        for item in pending {
            guard let base = state, item.baseline.device.id == base.device.id else { continue }
            switch item.request {
            case .standard(let change):
                let projected = base.projecting(change.action)
                state = projected
                extras = extras?.projecting(change.action, reading: projected)
            case .home(let action):
                extras = extras?.projecting(action, at: item.date)
            }
        }
        reading = state
        home = extras
    }

    func available(_ action: Action) -> Bool {
        guard let reading, signedIn, !failedRead, !busy else { return false }
        if action == .power(true) && timerInFlight { return false }
        return (try? reading.change(action)) != nil
    }

    func canSend(_ action: HomeAction) -> Bool {
        guard signedIn, !failedRead, !busy, let home, let reading, selected?.id == reading.device.id,
              home.permits(action, reading: reading) else { return false }
        if case .timer = action, pendingTimer { return false }
        return true
    }

    /// Calculate the next value at click time. SwiftUI can deliver two clicks
    /// to the same button closure before the next layout pass.
    private func adjustment(_ delta: Int) -> Action? {
        guard let reading, let target = reading.target, delta == -1 || delta == 1 else { return nil }
        if fine, reading.fahrenheit, let native = reading.nativeTarget {
            return .nativeTarget(native + delta)
        }
        return .target(target + delta)
    }

    func canAdjust(by delta: Int) -> Bool {
        adjustment(delta).map(available) ?? false
    }

    func adjust(by delta: Int, for id: String) {
        if let action = adjustment(delta) { request(action, for: id) }
    }

    func request(_ action: Action, for id: String) {
        guard available(action), let reading, selected?.id == id, reading.device.id == id,
              let change = try? reading.change(action) else { return }
        if demo {
            reported = try? preview.apply(change)
            return
        }
        enqueue(Adjustment(request: .standard(change), baseline: reading))
    }

    func requestHome(_ action: HomeAction, for id: String) {
        guard canSend(action), let reading, id == reading.device.id else { return }
        if demo {
            reportedHome = .simulated(reading, previous: reportedHome, change: action)
            if case .offset(let offset) = action {
                preview.simulateOffset(offset)
                reported = try? preview.read()
            }
            return
        }
        enqueue(Adjustment(request: .home(action), baseline: reading))
    }

    // Timers and automated checks sometimes need to wait for the actual result.
    // The views call the synchronous request methods above.
    func send(_ action: Action, for id: String) async {
        request(action, for: id)
        await finishSync()
    }

    func sendHome(_ action: HomeAction, for id: String) async {
        requestHome(action, for: id)
        await finishSync()
    }

    func finishSync() async { await syncTask?.value }

    private func enqueue(_ item: Adjustment) {
        if pending.isEmpty { notice = nil }
        var next = pending
        if item.turnsOff {
            // Do not make an off request wait behind unsent heat settings.
            // A write already in flight must finish before another is sent.
            next.removeAll { edit in
                guard edit.id != executing else { return false }
                switch edit.setting {
                case .target, .mode, .fan, .power: return true
                default: return false
                }
            }
            next.insert(item, at: executing == nil ? 0 : 1)
        } else {
            if let last = next.last, last.id != executing, last.setting == item.setting, item.replaceable {
                next.removeLast()
            }
            next.append(item)
        }
        pending = next
        guard syncTask == nil else { return }
        let ticket = generation
        let poll = pollTask
        syncTask = Task { [weak self] in
            // An older poll may update the reported state but cannot overwrite
            // pending choices or race a later readback.
            await poll?.value
            guard let self, self.generation == ticket else { return }
            await self.drain(ticket: ticket)
        }
    }

    private func drain(ticket: Int) async {
        defer {
            if ticket == generation {
                executing = nil
                syncTask = nil
            }
        }
        while ticket == generation, let item = pending.first {
            if item.setting == .target {
                // Wait for a short pause in a run of +/- clicks. Only unissued
                // values are replaced. Never resend a submitted change.
                await wait(160_000_000)
                guard ticket == generation, pending.first?.id == item.id else { continue }
            }
            executing = item.id
            do {
                guard let selected, item.baseline.device.id == selected.id,
                      (0...45).contains(Date().timeIntervalSince(item.date)) else { throw CloudError.changed }
                switch item.request {
                case .standard(let change):
                    try await writeStandard(change, baseline: item.baseline, device: selected, ticket: ticket)
                case .home(let action):
                    try await writeHome(action, ticket: ticket)
                }
            } catch {
                guard ticket == generation else { return }
                let superseded = item.replaceable && pending.dropFirst().contains { $0.setting == item.setting }
                if !superseded {
                    notice = (error as? CloudError)?.errorDescription ?? CloudError.notConfirmed.errorDescription
                }
            }
            guard ticket == generation else { return }
            executing = nil
            pending.removeFirst()
        }
    }

    private func writeStandard(_ intent: Change, baseline: Reading, device: Heater, ticket: Int) async throws {
        guard let session else { throw CloudError.session }
        let action = intent.action
        var submitted = false
        do {
            if action == .power(true) || failedRead || (reported?.time.timeIntervalSinceNow ?? -60) < -45 {
                let latest = try await service.read(device, session)
                guard ticket == generation else { return }
                reported = latest
                failedRead = false
                if action == .power(true) {
                    // A subsequent off click can cancel a start right up to dispatch.
                    if pending.dropFirst().contains(where: \.turnsOff) { return }
                    guard latest.on == false, latest.modeID == baseline.modeID,
                          latest.preciseTarget == baseline.preciseTarget else { throw CloudError.changed }
                }
            }
            guard let latest = reported, latest.device.id == device.id else { throw CloudError.changed }
            if intent.confirmed(by: latest) { return }
            let change = try latest.change(action)
            submitted = true
            try await service.write(change, to: device, session: session)
            for delay: UInt64 in [400_000_000, 1_100_000_000, 1_900_000_000] {
                guard ticket == generation else { return }
                await wait(delay)
                guard ticket == generation else { return }
                let snapshot = try await service.read(device, session)
                guard ticket == generation else { return }
                reported = snapshot
                if change.confirmed(by: snapshot) {
                    nextPoll = Date().addingTimeInterval(15)
                    if let link, pending.count == 1 { await refreshHome(link, ticket: ticket) }
                    return
                }
                if !snapshot.online { break }
            }
        } catch {
            guard ticket == generation else { return }
            if error as? CloudError == .session { failure(error); return }
            if submitted {
                if case CloudError.rejected = error {
                    nextPoll = Date().addingTimeInterval(2)
                    throw error
                }
                failedRead = true
                nextPoll = Date().addingTimeInterval(error as? CloudError == .limited ? 60 : 2)
                throw CloudError.notConfirmed
            }
            throw error
        }
        nextPoll = Date().addingTimeInterval(2)
        throw CloudError.notConfirmed
    }

    private func writeHome(_ action: HomeAction, ticket: Int) async throws {
        guard let link, let reported, !failedRead else { throw CloudError.changed }
        var submitted = false
        do {
            let current = try await homeAPI.read(link)
            guard ticket == generation else { return }
            acceptHome(current)
            if current.confirms(action) { return }
            guard current.permits(action, reading: reported) else { throw CloudError.changed }
            submitted = true
            try await homeAPI.send(action, link: link, state: current, reading: reported)
            for delay: UInt64 in [500_000_000, 1_500_000_000, 2_000_000_000] {
                guard ticket == generation else { return }
                await wait(delay)
                guard ticket == generation else { return }
                let updated = try await homeAPI.read(link)
                guard ticket == generation else { return }
                acceptHome(updated)
                if updated.confirms(action) { nextPoll = .distantPast; return }
                if !updated.online { break }
            }
        } catch {
            guard ticket == generation else { return }
            if error as? CloudError == .session { homeFailure(error) }
            else if error as? CloudError != .changed {
                homeError = (error as? CloudError)?.errorDescription ?? CloudError.notConfirmed.errorDescription
                homeNext = Date().addingTimeInterval(error as? CloudError == .limited ? 60 : 2)
                nextPoll = homeNext
            }
            if submitted { throw CloudError.notConfirmed }
            throw error
        }
        nextPoll = Date().addingTimeInterval(2)
        homeNext = nextPoll
        throw CloudError.notConfirmed
    }
}

extension Controller {
    private func saveDisplayPreference(_ key: String, _ value: Bool) {
        if production && !demo { UserDefaults.standard.set(value, forKey: key) }
    }

    private func savePreference(_ key: String, _ value: Bool) {
        if production && !demo && signedIn { UserDefaults.standard.set(value, forKey: key) }
    }

    private func prepare(_ device: Heater) {
        if demo || production || historyDirectory != nil {
            history = History(deviceID: device.id, demo: demo, directory: historyDirectory)
            samples = history?.samples ?? []
        }
        func preference(_ key: String, fallback: Bool = false) -> Bool {
            guard production, !demo else { return fallback }
            return UserDefaults.standard.object(forKey: key) as? Bool ?? fallback
        }
        windowAlert = preference("windowAlert")
        coldAlert = preference("coldAlert")
        glow = preference("glow")
        fine = preference("fine", fallback: true)
        showMenuTemperature = preference("showMenu")
        if demo { linked = true; external = 19.4; hasSensor = true }
    }

    func flushHistory() { history?.flush() }

    private func reset() {
        syncTask?.cancel()
        syncTask = nil
        pollTask?.cancel()
        pollTask = nil
        executing = nil
        pending = []
        history?.flush()
        history = nil
        samples = []
        localEnd = nil
        timerInFlight = false
        event = nil
        lastWindow = .distantPast
        lastCold = .distantPast
        reportedHome = nil
        link = nil
        linked = false
        homeError = nil
        disconnectSensor()
        page = .controls
    }

    func clearHistory() { history?.clear(); samples = [] }

    private func recordReading() {
        guard let r = reported, r.online, selected?.id == r.device.id else { return }
        if r.on == false { localEnd = nil }
        if demo { reportedHome = .simulated(r, previous: reportedHome) }
        guard let temp = r.room, let history else { return }
        let heating = r.on == true && r.device.modes.contains { $0.id == r.modeID && !$0.isFan }
        let target = r.canSetTarget ? r.preciseTarget : nil
        if let last = samples.last, (0..<58).contains(r.time.timeIntervalSince(last.date)),
           last.heating == heating && last.target == target && last.room == temp && last.external == external { return }
        let drop = history.record(Sample(date: r.time, room: temp, target: target, external: external, heating: heating))
        samples = history.samples
        if drop { reportWindow("Room temperature fell by at least 2°C in five minutes while heating. Check for an open window.") }
        if coldAlert && temp <= 5 && r.time.timeIntervalSince(lastCold) >= 1200 {
            lastCold = r.time
            notify("Room temperature is \(degrees(temp)). Check the room and heater.")
        }
    }

    private func reportWindow(_ message: String) {
        guard windowAlert, Date().timeIntervalSince(lastWindow) >= 1200 else { return }
        lastWindow = Date()
        notify(message)
    }

    func requestAlerts() async {
        guard production, !demo, windowAlert || coldAlert, Bundle.main.bundleIdentifier == "local.hearth.dreo" else { return }
        let ticket = generation
        let granted = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        if ticket == generation && granted != true { event = "Alerts will appear in DrePilot. Allow notifications in System Settings for desktop alerts." }
    }

    private func notify(_ text: String) {
        event = text
        guard production, !demo, Bundle.main.bundleIdentifier == "local.hearth.dreo" else { return }
        let content = UNMutableNotificationContent()
        content.title = selected?.name ?? "DrePilot"
        content.body = text
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)) { _ in }
    }

    func attachSensor(source: String, token: String, pickedFile: URL? = nil) async {
        guard signedIn, !demo, !sensorBusy else { return }
        do {
            let input = try ExternalSensor(source: source, token: token, pickedFile: pickedFile)
            await updateSensor(input)
        } catch { sensorError = error.localizedDescription }
    }

    private func updateSensor(_ input: ExternalSensor) async {
        let ticket = sensorGeneration
        sensorBusy = true
        do {
            let value = try await input.read()
            guard ticket == sensorGeneration else { return }
            sensor = input
            external = value
            hasSensor = true
            sensorError = nil
        } catch {
            guard ticket == sensorGeneration else { return }
            external = nil
            sensorError = (error as? ExternalSensorError)?.localizedDescription ?? "Couldn’t read this thermometer."
        }
        lastSensor = Date()
        sensorBusy = false
    }

    func disconnectSensor() {
        sensorGeneration += 1
        sensorBusy = false
        sensor = nil
        hasSensor = false
        external = nil
        sensorError = nil
    }

    func startMacTimer(_ minutes: Int, now: Date = Date()) {
        guard HomeAction.minutes.contains(minutes), !pendingTimer, !linked || (reportedHome?.online == true && reportedHome?.timerOff == nil),
              available(.power(false)), reported?.on == true, reading?.locked == false else { return }
        localEnd = now.addingTimeInterval(Double(minutes) * 60)
        event = nil
    }

    func cancelMacTimer() { localEnd = nil }

    func tick(now: Date = Date()) async {
        guard signedIn else { return }
        if !demo, let sensor, !sensorBusy, now.timeIntervalSince(lastSensor) >= 60 {
            if now.timeIntervalSince(lastSensor) > 125 { external = nil }
            let ticket = sensorGeneration
            Task { if ticket == sensorGeneration { await updateSensor(sensor) } }
        }
        guard !inUse else { return }
        if demo, let end = reportedHome?.offDate, end <= now {
            reported = try? preview.read()
            await send(.power(false), for: "preview")
            return
        }
        if let end = localEnd, now >= end, let id = selected?.id {
            let ticket = generation
            localEnd = nil
            guard now.timeIntervalSince(end) < 60 else {
                notify("Mac timer missed its deadline. Check the heater now.")
                return
            }
            // Resolve power again before the only allowed timer action.
            timerInFlight = true
            defer { if ticket == generation { timerInFlight = false } }
            await refresh()
            guard generation == ticket else { return }
            if available(.power(false)) && Date().timeIntervalSince(end) < 60 {
                await send(.power(false), for: id)
            } else if changingPower {
                // An off click during the timer's refresh is already in flight.
                await finishSync()
            }
            guard generation == ticket else { return }
            if reported?.on == false && reported?.online == true && !failedRead {
                event = "Mac timer finished. Dreo reports the heater is off."
            } else { notify("Mac timer could not confirm power off. Check the heater now.") }
            return
        }
        await refresh(automatic: true)
    }
}

extension Controller {
    var canRememberHome: Bool { saved && production && !demo }

    private func forgetHome() {
        guard production, !demo, UserDefaults.standard.bool(forKey: "savedHome") else { return }
        do {
            try homeStore.clear()
            UserDefaults.standard.removeObject(forKey: "savedHome")
        } catch { warning = "Couldn’t remove the Dreo Home session from Keychain." }
    }

    func disconnectHome() {
        guard !inUse, !demo else { return }
        forgetHome()
        link = nil
        reportedHome = nil
        linked = false
        homeError = nil
    }

    func connectHome(email: String = "", password: String = "", remember: Bool = false, savedToken: Session? = nil) async {
        guard signedIn, !inUse, !demo, let device = selected, device.model.uppercased() == "DR-HSH006S" else { return }
        let ticket = generation
        busy = true
        homeError = nil
        defer { if ticket == generation { busy = false } }
        do {
            let token: Session
            if let savedToken { token = savedToken }
            else {
                token = try await homeAPI.login(email: email.trimmingCharacters(in: .whitespacesAndNewlines),
                                                password: password, region: region)
            }
            guard ticket == generation else { return }
            let matched = try await homeAPI.match(device, session: token)
            guard ticket == generation else { return }
            let snapshot = try await homeAPI.read(matched)
            guard ticket == generation else { return }
            link = matched
            linked = true
            acceptHome(snapshot)
            if savedToken == nil {
                forgetHome()
                if remember && canRememberHome {
                    do {
                        try homeStore.save(token)
                        UserDefaults.standard.set(true, forKey: "savedHome")
                    } catch { warning = "Extra controls connected for this session only. Couldn’t update Keychain." }
                }
            }
        } catch {
            guard ticket == generation else { return }
            if error as? CloudError == .incompatible {
                homeError = "This account didn’t list the same Atom 316S. Check the account in Dreo Home."
            } else { homeFailure(error) }
        }
    }

    #if DEBUG
    func simulateMenuHeat() {
        guard !production, !demo, let reported, reported.device.id == "preview" else { return }
        linked = true
        acceptHome(.simulated(reported))
    }
    #endif

    private func acceptHome(_ snapshot: HomeState) {
        if snapshot.online && snapshot.detected == true && reportedHome?.detected != true {
            reportWindow("Your heater reports an open window. Check the room.")
        }
        reportedHome = snapshot
        homeError = snapshot.online ? nil : "Dreo Home reports this heater is offline."
        homeNext = Date().addingTimeInterval(28)
    }

    private func homeFailure(_ error: Error) {
        homeNext = Date().addingTimeInterval(60)
        homeError = (error as? CloudError)?.errorDescription ?? "Extra controls couldn’t reach Dreo Home."
        reportedHome = nil
        if error as? CloudError == .session {
            link = nil
            linked = false
            forgetHome()
        }
    }

    private func refreshHome(_ matched: HomeLink, ticket: Int) async {
        do {
            let state = try await homeAPI.read(matched)
            if ticket == generation { acceptHome(state) }
        } catch { if ticket == generation { homeFailure(error) } }
    }

}

func degrees(_ n: Double) -> String {
    n.formatted(.number.precision(.fractionLength(0...1))) + "°C"
}
