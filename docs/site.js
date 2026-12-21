// A self-contained simulation. No account, network requests or real commands.
const find = selector => document.querySelector(selector);
const indicator = find('.indicator');
const panel = find('#panel');
const mode = find('#mode');
const target = find('#target');
const toggle = find('#toggle');
const modes = document.querySelectorAll('#panel > .segments button');
const speeds = document.querySelectorAll('#fan-settings button');
let fahrenheit = 70;
let power = true;
let selectedMode = 'Eco';
let speed = 'F1';

function update() {
  const celsius = (fahrenheit - 32) * 5 / 9;
  const eco = selectedMode === 'Eco';
  const fan = selectedMode === 'Fan';
  const active = power && !fan && (!eco || celsius > 19.4);
  indicator.classList.toggle('idle', !active);
  mode.classList.toggle('heating', active);
  mode.textContent = !power ? 'Standby' : active ? 'Heating' : fan ? 'Fan only' : 'Idle';
  toggle.setAttribute('aria-checked', String(power));
  for (const button of modes) {
    button.disabled = !power;
    button.setAttribute('aria-pressed', String(selectedMode === button.textContent));
  }
  for (const button of speeds) button.setAttribute('aria-pressed', String(speed === button.textContent));
  find('#eco-settings').hidden = !power || !eco;
  find('#fan-settings').hidden = !power || !fan;
  target.textContent = celsius.toFixed(1) + '°C';
  find('#less').disabled = fahrenheit === 41;
  find('#more').disabled = fahrenheit === 85;
  find('#hint').textContent = !power ? 'The demo heater is off.' : fan ? 'The fan runs without heat.' :
    !eco ? 'Switch to Eco to set a temperature.' :
    active ? 'Try lowering the target below 19.4°C.' : 'The room is warm enough. Heating paused.';
}
for (const button of modes) button.onclick = () => { selectedMode = button.textContent; update(); };
for (const button of speeds) button.onclick = () => { speed = button.textContent; update(); };
update();

function showPanel(open) {
  panel.hidden = !open;
  find('#reopen').hidden = open;
  find('#hint').hidden = !open;
  indicator.setAttribute('aria-expanded', String(open));
}
indicator.onclick = () => showPanel(panel.hidden);
find('#close').onclick = () => { showPanel(false); indicator.focus(); };
find('#reopen').onclick = () => { showPanel(true); toggle.focus(); };
find('#less').onclick = () => { fahrenheit--; update(); };
find('#more').onclick = () => { fahrenheit++; update(); };
toggle.onclick = () => { power = !power; update(); };
find('#reset').onclick = () => { power = true; fahrenheit = 70; selectedMode = 'Eco'; speed = 'F1'; update(); };

const screenImage = find('#screen');
const buttons = document.querySelectorAll('[data-image]');
function showScreen(selected) {
  for (const button of buttons) button.setAttribute('aria-pressed', String(button === selected));
  screenImage.src = 'assets/' + selected.dataset.image + '.webp';
  screenImage.alt = selected.dataset.alt;
  screenImage.closest('a').href = screenImage.src;
}
for (const button of buttons) button.onclick = () => showScreen(button);

const viewer = find('#viewer');
const fullSize = find('#full-size');
if (typeof viewer?.showModal === 'function') {
  for (const link of document.querySelectorAll('a.shot')) {
    link.addEventListener('click', event => {
      if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
      event.preventDefault();
      const shot = link.querySelector('img:last-child');
      find('#original').href = link.href;
      fullSize.src = link.href;
      fullSize.alt = shot.alt;
      find('#caption').textContent = shot.alt;
      viewer.showModal();
    });
  }
  viewer.addEventListener('click', event => {
    if (event.target === viewer) viewer.close();
  });
}
