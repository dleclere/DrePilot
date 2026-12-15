// A self-contained simulation. No account, network requests or real commands.
const find = selector => document.querySelector(selector);
const indicator = find('.indicator');
const panel = find('#panel');
const mode = find('#mode');
const target = find('#target');
const toggle = find('#toggle');
let fahrenheit = 70;
let power = true;
function update() {
  const celsius = (fahrenheit - 32) * 5 / 9;
  const active = power && celsius > 19.4;
  indicator.classList.toggle('idle', !active);
  mode.textContent = power ? (active ? 'Eco · Heating' : 'Eco · Idle') : 'Standby';
  target.textContent = power ? celsius.toFixed(1) + '°C' : '—';
  toggle.querySelector('span').textContent = power ? 'Turn off' : 'Turn on';
  find('#less').disabled = !power || fahrenheit === 41;
  find('#more').disabled = !power || fahrenheit === 85;
  find('#hint').textContent = !power ? 'Demo heater off' : active ? 'Try the + and − controls' : 'Below room temperature · heating paused';
}
function showPanel(open) {
  panel.hidden = !open;
  find('#reopen').hidden = open;
  find('#hint').hidden = !open;
  indicator.setAttribute('aria-expanded', String(open));
}
indicator.onclick = () => showPanel(panel.hidden);
find('#close').onclick = () => { showPanel(false); indicator.focus(); };
find('#reopen').onclick = () => { showPanel(true); find('#reset').focus(); };
find('#less').onclick = () => { fahrenheit--; update(); };
find('#more').onclick = () => { fahrenheit++; update(); };
toggle.onclick = () => { power = !power; update(); };
find('#reset').onclick = () => { power = true; fahrenheit = 70; update(); };

const screenImage = find('#screen');
const buttons = document.querySelectorAll('[data-image]');
function showScreen(selected) {
  for (const button of buttons) button.setAttribute('aria-pressed', String(button === selected));
  screenImage.src = 'assets/' + selected.dataset.image + '.webp';
  screenImage.alt = selected.dataset.alt;
}
for (const button of buttons) button.onclick = () => showScreen(button);
find('.panel-bottom a').onclick = () => showScreen(buttons[0]);
