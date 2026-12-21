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
    private let homeStore: SessionStore
    // Only account credentials survive device selection. A link, its capabilities
    // and its most recent readings always belong to a single matched heater.
    private var homeAccount: Session?
    private var homeRetryToken: Session?
    private var homeNeedsUnlock = false
    private var homeUnlockFailed = false
    private var homeRenewal: RenewalLogin?
    private var homeRenewAfter = Date.distantPast
    private var homeLimitedUntil = Date.distantPast
    private var renewal: RenewalLogin?
    private var renewAfter = Date.distantPast
    private var limitedUntil = Date.distantPast
    private var connectionReady = true
    private var routeRevision = 0
    private var recoveryPending = false
    private var retryDiscovery = false
    private var retryUnlock = false
    private var failures = 0
    private var lastAddress = ""
    private(set) var signInHint: (email: String, route: LoginRoute, remember: Bool, device: String?)?
    @Published private(set) var canRetryKeychain = false
    @Published private(set) var renewing = false
    var autoRenewalEnabled: Bool { renewal != nil || homeRenewal != nil }

    func disableRenewal() {
        objectWillChange.send()
        renewal = nil
        homeRenewal = nil
    }
    private let production: Bool
    private let historyDirectory: URL?
    private var ticker: Timer?
    private var timerInFlight = false
    var pendingTimer: Bool { localEnd != nil || timerInFlight }
    private var preview = PreviewHeater()
    private var previewFan = PreviewHeater.fan()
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
         homeStore: SessionStore = Keychain(account: "Dreo Home"),
         wait: @escaping (UInt64) async -> Void = { try? await Task.sleep(nanoseconds: $0) }) {
        self.production = production
        self.historyDirectory = historyDirectory
        self.homeAPI = homeAPI
        self.service = service
        self.storage = storage
        self.homeStore = homeStore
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
        await restoreSavedSession()
    }

    func restoreSavedSession() async {
        guard !restoring, !signedIn, !busy else { return }
        let ticket = generation
        canRetryKeychain = false
        retryUnlock = false
        warning = nil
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
            guard ticket == generation, !signedIn else { return }
            retryUnlock = error as? Keychain.KeyError == .temporarilyUnavailable
            canRetryKeychain = true
            warning = "Couldn’t read the saved session. Unlock Keychain and try again, or sign in."
        }
    }

    func connectionInterrupted() {
        connectionReady = false
        guard signedIn, !demo else { return }
        routeRevision += 1
        pollTask?.cancel()
        // A queued request was based on the previous connection. A request
        // already submitted may still complete, so never dispatch it again.
        pending.removeAll { $0.id != executing }
        sensorGeneration += 1
        sensorBusy = false
        failedRead = true
        reportedHome = nil
        external = nil
        lastSensor = .distantPast
        notice = "Waiting for a connection. DrePilot will retry automatically."
    }

    func connectionRestored() async {
        connectionReady = true
        guard !demo else { return }
        if retryUnlock, !signedIn { await restoreSavedSession(); return }
        guard signedIn else { return }
        notice = Date() < limitedUntil ? CloudError.limited.errorDescription : nil
        if homeUnlockFailed { homeNeedsUnlock = true; homeUnlockFailed = false }
        recoveryPending = true
        await tick()
    }

    private func resumeWhenIdle() {
        guard recoveryPending, !inUse, !timerInFlight, connectionReady, signedIn, !demo else { return }
        Task { [weak self] in
            guard let self, self.recoveryPending else { return }
            await self.tick()
        }
    }

    func login(email: String, password: String, remember: Bool, route: LoginRoute = .automatic, autoRenew: Bool = false) async {
        guard !inUse, !signedIn, !restoring else { return }
        guard Date() >= limitedUntil else { notice = CloudError.limited.errorDescription; return }
        notice = nil
        warning = nil
        busy = true
        let ticket = generation
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let token = try await service.login(email: address, password: password, route: route)
            guard ticket == generation else { return }
            lastAddress = address
            renewal = autoRenew ? RenewalLogin(email: address, password: password, route: token.region == "EU" ? .europe : .automatic) : nil
            retryUnlock = false
            canRetryKeychain = false
            session = token
            signedIn = true
            do {
                if remember { try await storage.persist(token); saved = true }
                else { try storage.clear(); saved = false; forgetHome() }
            } catch { warning = "Couldn’t update Keychain. Check saved sessions before leaving this Mac." }
            guard ticket == generation else { return }
            busy = false
            await discover()
        } catch {
            guard ticket == generation else { return }
            busy = false
            failure(error)
        }
    }

    func startPreview() {
        guard !inUse, !signedIn, !restoring else { return }
        demo = true
        signedIn = true
        preview = PreviewHeater(nativeFahrenheit: true)
        previewFan = .fan()
        devices = [preview.device, previewFan.device]
        selected = preview.device
        prepare(preview.device)
        reported = try? preview.read()
        failedRead = false
        notice = nil
        warning = nil
    }

    func leave() { endSession(expired: false) }

    private func endSession(expired: Bool) {
        generation += 1
        if !demo {
            signInHint = expired ? (lastAddress, region == "EU" ? .europe : .automatic, saved, selected?.id) : nil
            lastAddress = ""
            disableRenewal()
            renewAfter = .distantPast
            limitedUntil = .distantPast
            failures = 0
            retryDiscovery = false
            recoveryPending = false
            canRetryKeychain = false
            retryUnlock = false
        }
        notice = nil
        warning = nil
        reset()
        if !demo {
            // A rejected Open API token says nothing about the separate Home
            // connection. Re-match the exact heater after the next sign-in.
            if !expired { forgetHome() }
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
        guard !inUse, session != nil, Date() >= limitedUntil else { return }
        guard connectionReady else { retryDiscovery = true; connectionInterrupted(); return }
        let ticket = generation
        busy = true
        retryDiscovery = true
        notice = nil
        defer { resumeWhenIdle() }
        do {
            let list = try await authenticatedRead(ticket: ticket) { try await service.heaters($0) }
            guard ticket == generation else { return }
            busy = false
            guard connectionReady else { return }
            retryDiscovery = false
            failures = 0
            failedRead = false
            devices = list
            let preferred = selected?.id ?? signInHint?.device
            let current = list.first { $0.id == preferred }
            if signInHint != nil, preferred != nil, current == nil { forgetHome() }
            signInHint = nil
            if pendingTimer, let selected,
               current?.model != selected.model || current?.family != selected.family {
                cancelMacTimer()
                let message = "Dreo no longer lists the selected device. Mac timer cancelled. Check the device now."
                warning = message
                notify(message)
            }
            if let first = current ?? list.first { await choose(first) }
            else {
                nextPoll = .distantFuture
                reset(); selected = nil; reported = nil
            }
        } catch {
            guard ticket == generation else { return }
            busy = false
            guard connectionReady else { return }
            failedRead = true
            failure(error)
        }
    }

    func choose(_ candidate: Heater) async {
        guard !busy, !syncing, !renewing, !timerInFlight,
              let device = devices.first(where: { $0.id == candidate.id }) else { return }
        if pendingTimer && selected?.id != device.id { notice = "Cancel the Mac timer before switching devices."; return }
        generation += 1
        pollTask?.cancel()
        pollTask = nil
        if selected?.id != device.id || selected?.model != device.model || selected?.family != device.family {
            reset(keepingHomeAccount: true)
            prepare(device)
        } else if link != nil {
            // Find Devices can supply a new control profile for the same serial.
            link = nil
            linked = false
            reportedHome = nil
            homeNext = .distantPast
        }
        refreshing = false
        selected = device
        reported = nil
        notice = nil
        if !device.isFan, !demo, link == nil {
            homeRetryToken = homeAccount ?? homeRetryToken
            homeNeedsUnlock = homeRetryToken == nil && production && saved && UserDefaults.standard.bool(forKey: "savedHome")
        }
        await refresh()
    }

    func refresh(automatic: Bool = false) async {
        guard !inUse, let device = selected, signedIn else { return }
        if !demo && (!connectionReady || Date() < limitedUntil) { return }
        if automatic && Date() < nextPoll { return }
        if demo {
            reported = try? (device.isFan ? previewFan : preview).read()
            nextPoll = Date().addingTimeInterval(15)
            if !automatic { notice = nil }
            return
        }
        guard session != nil else { return }
        let ticket = generation
        refreshing = true
        let task = Task { await poll(device, automatic: automatic, ticket: ticket) }
        pollTask = task
        await task.value
        guard ticket == generation else { return }
        pollTask = nil
        refreshing = false
        if !task.isCancelled && !failedRead { await restoreHomeIfNeeded(ticket: ticket) }
        resumeWhenIdle()
    }

    private func poll(_ device: Heater, automatic: Bool, ticket: Int) async {
        guard ticket == generation else { return }
        do {
            let latest = try await authenticatedRead(ticket: ticket) { try await service.read(device, $0) }
            guard ticket == generation, !Task.isCancelled, connectionReady else { return }
            failures = 0
            reported = latest
            if !automatic || failedRead { notice = nil }
            failedRead = false
            nextPoll = Date().addingTimeInterval(15)
            if let link, Date() >= homeLimitedUntil, !automatic || Date() >= homeNext { await refreshHome(link, ticket: ticket) }
        } catch {
            guard ticket == generation, !Task.isCancelled, connectionReady else { return }
            failedRead = true
            failure(error)
        }
    }

    /// Confirm an authentication failure with a single read. A temporary
    /// rejection after wake must not destroy a valid session. Never use this
    /// helper for login, control requests or WebSocket messages.
    private func confirmedRead<T>(ticket: Int, _ read: () async throws -> T) async throws -> T {
        try checkConnection(ticket)
        do { return try await read() }
        catch CloudError.session {
            try checkConnection(ticket)
            await wait(450_000_000)
            try checkConnection(ticket)
            return try await read()
        }
    }

    private func authenticatedRead<T>(ticket: Int, _ read: (Session) async throws -> T) async throws -> T {
        guard let current = session else { throw CloudError.session }
        do { return try await confirmedRead(ticket: ticket) { try await read(current) } }
        catch CloudError.session {
            guard let renewal else { throw CloudError.session }
            let fresh = try await renew(renewal, home: false, ticket: ticket)
            session = fresh
            if saved, current.raw != fresh.raw { await persistRenewal(fresh, in: storage) }
            try checkConnection(ticket)
            return try await read(fresh)
        }
    }

    private func checkConnection(_ ticket: Int) throws {
        guard ticket == generation, connectionReady, !Task.isCancelled else { throw CancellationError() }
    }

    private func renew(_ login: RenewalLogin, home: Bool, ticket: Int) async throws -> Session {
        try checkConnection(ticket)
        guard !renewing, Date() >= (home ? homeRenewAfter : renewAfter) else { throw CloudError.limited }
        let earliest = Date().addingTimeInterval(60)
        if home { homeRenewAfter = earliest } else { renewAfter = earliest }
        renewing = true
        defer { renewing = false }
        let fresh: Session
        do {
            if home { fresh = try await homeAPI.renew(login) }
            else { fresh = try await service.renew(login) }
        } catch CloudError.credentials { throw CloudError.session }
        catch CloudError.session { throw CloudError.session }
        catch CloudError.limited { throw CloudError.limited }
        catch CloudError.network { throw CloudError.network }
        catch { throw CloudError.unavailable }
        try checkConnection(ticket)
        guard (region == "EU") == (fresh.region == "EU") else { throw CloudError.session }
        return fresh
    }

    private func persistRenewal(_ fresh: Session, in store: SessionStore) async {
        let prior = busy
        busy = true
        defer { busy = prior }
        do { try await store.persist(fresh) }
        catch { warning = "Connected for now. Keychain couldn’t save the renewed session." }
    }

    private func failure(_ error: Error) {
        let cloud = error as? CloudError
        let transient = cloud == .network || cloud == .unavailable
        let intervals: [TimeInterval] = [5, 10, 20, 40, 60]
        nextPoll = Date().addingTimeInterval(transient ? intervals[failures] : 60)
        if transient { failures = min(failures + 1, intervals.count - 1) }
        if cloud == .limited { limitedUntil = nextPoll }
        if cloud == .session {
            let pending = pendingTimer
            endSession(expired: true)
            if pending {
                warning = "Mac timer cancelled because the session expired. Check the device now."
                if let warning { notify(warning); notice = warning; return }
            }
        }
        notice = transient && signedIn ? "Can’t reach Dreo. Retrying automatically…" :
            cloud?.errorDescription ?? "Couldn’t complete this request. Refresh and try again."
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
        guard let reading, signedIn, !failedRead, !busy, !renewing, demo || Date() >= limitedUntil else { return false }
        if action == .power(true) && timerInFlight { return false }
        return (try? reading.change(action)) != nil
    }

    func canSend(_ action: HomeAction) -> Bool {
        guard signedIn, linked, !failedRead, !busy, !renewing, Date() >= homeLimitedUntil,
              let home, let reading, selected?.id == reading.device.id,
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
            reported = try? (reading.device.isFan ? previewFan.apply(change) : preview.apply(change))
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
                case .target, .mode, .fan, .swing, .power: return true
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
                resumeWhenIdle()
            }
        }
        while ticket == generation, let item = pending.first {
            if item.setting == .target || item.setting == .fan {
                // Wait for a short pause in a run of +/- clicks. Only unissued
                // values are replaced. Never resend a submitted change.
                await wait(160_000_000)
                guard ticket == generation, pending.first?.id == item.id else { continue }
            }
            executing = item.id
            do {
                guard connectionReady, Date() >= limitedUntil, let selected, item.baseline.device.id == selected.id,
                      (0...45).contains(Date().timeIntervalSince(item.date)) else { throw CloudError.changed }
                switch item.request {
                case .standard(let change):
                    try await writeStandard(change, baseline: item.baseline, device: selected, ticket: ticket)
                case .home(let action):
                    try await writeHome(action, ticket: ticket)
                }
            } catch {
                guard ticket == generation else { return }
                if error as? CloudError == .session {
                    // A control request may have reached Dreo. Discard the
                    // queue and revalidate using reads only, never replay it.
                    pending = []
                    failedRead = true
                    await refresh()
                    guard ticket == generation else { return }
                    if signedIn && !failedRead { notice = CloudError.notConfirmed.errorDescription }
                    executing = nil
                    continue
                }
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
        let revision = routeRevision
        var submitted = false
        do {
            if action == .power(true) || failedRead || (reported?.time.timeIntervalSinceNow ?? -60) < -45 {
                let latest = try await service.read(device, session)
                guard ticket == generation, revision == routeRevision, connectionReady else { throw CloudError.changed }
                reported = latest
                failedRead = false
                if action == .power(true) {
                    // A subsequent off click can cancel a start right up to dispatch.
                    if pending.dropFirst().contains(where: \.turnsOff) { return }
                    guard latest.on == false, latest.modeID == baseline.modeID,
                          latest.fanSpeed == baseline.fanSpeed, latest.preciseTarget == baseline.preciseTarget else { throw CloudError.changed }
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
                    if let link, pending.count == 1, connectionReady, Date() >= homeLimitedUntil {
                        await refreshHome(link, ticket: ticket)
                    }
                    return
                }
                if !snapshot.online { break }
            }
        } catch {
            guard ticket == generation else { return }
            if error as? CloudError == .session { throw CloudError.session }
            if error as? CloudError == .limited { limitedUntil = Date().addingTimeInterval(60) }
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
        guard let link, let reported, !failedRead, Date() >= homeLimitedUntil else { throw CloudError.changed }
        let revision = routeRevision
        var submitted = false
        do {
            let current = try await homeAPI.read(link)
            guard ticket == generation, revision == routeRevision, connectionReady else { throw CloudError.changed }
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
            if error as? CloudError == .session { throw CloudError.session }
            if error as? CloudError == .limited { homeFailure(error) }
            else if error as? CloudError != .changed {
                homeError = (error as? CloudError)?.errorDescription ?? CloudError.notConfirmed.errorDescription
                homeNext = Date().addingTimeInterval(2)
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
        let enableHistory = demo ? !device.isFan : (production || historyDirectory != nil)
        if enableHistory {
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
        if demo && !device.isFan { linked = true; external = 19.4; hasSensor = true }
    }

    func flushHistory() { history?.flush() }

    func prepareForTermination() {
        // Only after quitting has been confirmed. The widget must not keep
        // advertising an off request that this Mac can no longer send.
        cancelMacTimer()
        flushHistory()
    }

    private func reset(keepingHomeAccount: Bool = false) {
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
        homeNeedsUnlock = false
        homeUnlockFailed = false
        homeRetryToken = nil
        if !keepingHomeAccount {
            homeAccount = nil
            homeRenewal = nil
            homeRenewAfter = .distantPast
            homeLimitedUntil = .distantPast
        }
        homeNext = .distantPast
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
        if demo && !r.device.isFan { reportedHome = .simulated(r, previous: reportedHome) }
        guard let temp = r.room, let history else { return }
        let heating = !r.device.isFan && r.on == true && r.device.modes.contains { $0.id == r.modeID && !$0.isFan }
        let target = r.canSetTarget ? r.preciseTarget : nil
        if let last = samples.last, (0..<58).contains(r.time.timeIntervalSince(last.date)),
           last.heating == heating && last.target == target && last.room == temp && last.external == external { return }
        let drop = history.record(Sample(date: r.time, room: temp, target: target, external: external, heating: heating))
        samples = history.samples
        guard !r.device.isFan else { return }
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

    var canStartMacTimer: Bool {
        guard !pendingTimer, available(.power(false)), reported?.on == true, reading?.locked == false else { return false }
        guard linked else { return true }
        guard let home = currentHome(at: Date()) else { return false }
        return home.timerOff == nil
    }

    func startMacTimer(_ minutes: Int, now: Date = Date()) {
        guard HomeAction.minutes.contains(minutes), canStartMacTimer else { return }
        localEnd = now.addingTimeInterval(Double(minutes) * 60)
        event = nil
    }

    func cancelMacTimer() { localEnd = nil }

    func tick(now: Date = Date()) async {
        guard signedIn else { return }
        if !demo, !connectionReady {
            if let end = localEnd, now.timeIntervalSince(end) >= 60 {
                localEnd = nil
                notify("Mac timer missed its deadline. Check the device now.")
            }
            return
        }
        if !demo, let sensor, !sensorBusy, now.timeIntervalSince(lastSensor) >= 60 {
            if now.timeIntervalSince(lastSensor) > 125 { external = nil }
            let ticket = sensorGeneration
            Task { if ticket == sensorGeneration { await updateSensor(sensor) } }
        }
        guard !inUse, !timerInFlight else { return }
        if recoveryPending {
            recoveryPending = false
            nextPoll = .distantPast
            homeNext = .distantPast
        }
        if demo, selected?.isFan == false, let end = reportedHome?.offDate, end <= now {
            reported = try? preview.read()
            await send(.power(false), for: "preview")
            return
        }
        if let end = localEnd, now >= end, let id = selected?.id {
            let ticket = generation
            localEnd = nil
            guard now.timeIntervalSince(end) < 60 else {
                notify("Mac timer missed its deadline. Check the device now.")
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
                let kind = selected?.isFan == true ? "fan" : "heater"
                event = "Mac timer finished. Dreo reports the \(kind) is off."
            } else { notify("Mac timer could not confirm power off. Check the device now.") }
            return
        }
        guard demo || now >= nextPoll else { return }
        if retryDiscovery || (!demo && selected == nil && devices.isEmpty && nextPoll == .distantPast) {
            await discover()
        } else { await refresh(automatic: true) }
    }
}

extension Controller {
    var canRememberHome: Bool { saved && production && !demo }

    private func restoreHomeIfNeeded(ticket: Int) async {
        guard selected?.isFan == false, link == nil, !inUse, !demo, connectionReady, Date() >= homeLimitedUntil else { return }
        if homeNeedsUnlock {
            guard production, saved else { return }
            homeNeedsUnlock = false
            busy = true
            defer { if ticket == generation { busy = false } }
            do {
                let prior = try await homeStore.restoreToken()
                guard ticket == generation else { return }
                homeRetryToken = prior
            } catch {
                guard ticket == generation else { return }
                homeUnlockFailed = error as? Keychain.KeyError == .temporarilyUnavailable
                homeError = "Couldn’t read the Dreo Home session. Unlock Keychain or reconnect."
            }
        }
        if let token = homeRetryToken, Date() >= homeNext, ticket == generation, connectionReady {
            await connectHome(savedToken: token)
        }
    }

    // Match again after a switch or renewal, even if a previous heater was on
    // this account. No control request is used to discover device capabilities.
    private func matchHome(_ device: Heater, token: Session, ticket: Int) async throws -> (HomeLink, HomeState) {
        let matched = try await confirmedRead(ticket: ticket) { try await homeAPI.match(device, session: token) }
        let snapshot = try await confirmedRead(ticket: ticket) { try await homeAPI.read(matched) }
        try checkConnection(ticket)
        return (matched, snapshot)
    }

    private func renewHome(_ device: Heater, ticket: Int) async throws -> (HomeLink, HomeState) {
        guard let homeRenewal else { throw CloudError.session }
        let token = try await renew(homeRenewal, home: true, ticket: ticket)
        let result = try await matchHome(device, token: token, ticket: ticket)
        homeAccount = token
        if canRememberHome, UserDefaults.standard.bool(forKey: "savedHome") {
            await persistRenewal(token, in: homeStore)
            try checkConnection(ticket)
        }
        return result
    }

    private func readHome(_ matched: HomeLink, ticket: Int) async throws -> HomeState {
        do { return try await confirmedRead(ticket: ticket) { try await homeAPI.read(matched) } }
        catch CloudError.session {
            guard let selected else { throw CloudError.session }
            let (replacement, state) = try await renewHome(selected, ticket: ticket)
            link = replacement
            return state
        }
    }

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
        homeAccount = nil
        homeRetryToken = nil
        homeRenewal = nil
        homeNeedsUnlock = false
        homeUnlockFailed = false
        link = nil
        reportedHome = nil
        linked = false
        homeError = nil
    }

    func connectHome(email: String = "", password: String = "", remember: Bool = false, autoRenew: Bool = false, savedToken: Session? = nil) async {
        guard signedIn, !inUse, !demo, connectionReady, Date() >= homeLimitedUntil, let device = selected, !device.isFan, link == nil else { return }
        let ticket = generation
        busy = true
        homeError = nil
        defer { if ticket == generation { busy = false; resumeWhenIdle() } }
        do {
            let token: Session
            if let savedToken { token = savedToken }
            else {
                token = try await homeAPI.login(email: email.trimmingCharacters(in: .whitespacesAndNewlines),
                                                password: password, region: region)
            }
            guard ticket == generation else { return }
            homeRetryToken = token
            let matched: HomeLink
            let snapshot: HomeState
            do {
                (matched, snapshot) = try await matchHome(device, token: token, ticket: ticket)
                homeAccount = token
            } catch CloudError.session where savedToken != nil {
                (matched, snapshot) = try await renewHome(device, ticket: ticket)
            }
            homeRetryToken = nil
            homeNeedsUnlock = false
            homeUnlockFailed = false
            link = matched
            linked = true
            acceptHome(snapshot)
            if savedToken == nil {
                let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
                homeRenewal = autoRenew ? RenewalLogin(email: address, password: password, route: region == "EU" ? .europe : .automatic) : nil
                if remember && canRememberHome {
                    do {
                        try await homeStore.persist(token)
                        UserDefaults.standard.set(true, forKey: "savedHome")
                    } catch { warning = "Extra controls connected for this session only. Couldn’t update Keychain." }
                } else { forgetHome() }
            }
        } catch {
            guard ticket == generation else { return }
            if savedToken == nil { homeRetryToken = nil }
            guard connectionReady else { homeError = "Waiting for a connection."; return }
            if error as? CloudError == .incompatible {
                homeRetryToken = nil
                homeError = "Dreo Home didn’t list the same heater. Check that you used the account paired with this device."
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
        if error as? CloudError == .limited { homeLimitedUntil = homeNext }
        homeError = (error as? CloudError)?.errorDescription ?? "Extra controls couldn’t reach Dreo Home."
        reportedHome = nil
        if error as? CloudError == .session || error as? CloudError == .incompatible {
            homeError = "Reconnect Dreo Home in Device to restore extra controls."
            homeAccount = nil
            homeRenewal = nil
            homeRetryToken = nil
            link = nil
            linked = false
            forgetHome()
        }
    }

    private func refreshHome(_ matched: HomeLink, ticket: Int) async {
        do {
            let state = try await readHome(matched, ticket: ticket)
            try checkConnection(ticket)
            acceptHome(state)
        } catch {
            if ticket == generation, !Task.isCancelled, connectionReady { homeFailure(error) }
        }
    }

}

func degrees(_ n: Double) -> String {
    n.formatted(.number.precision(.fractionLength(0...1))) + "°C"
}
