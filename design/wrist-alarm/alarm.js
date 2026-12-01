(() => {
  const root = document.getElementById('wrist-alarm-review');
  const screens = Array.from(root.querySelectorAll('.alarm-phone'));
  const editor = root.querySelector('.alarm-sheet');
  const field = editor.querySelector('input');
  const state = { scenario: 'Scheduled', wakeTime: '07:00' };

  function render() {
    const disconnected = state.scenario === 'Disconnected';
    const off = state.scenario === 'Schedule off';
    const skipped = state.scenario === 'Skipped today';
    const dismissed = state.scenario === 'Dismissed';
    const ringing = state.scenario === 'Vibrating';
    const [hour, minute] = state.wakeTime.split(':').map(Number);
    const clock = (hour % 12 || 12) + ':' + String(minute).padStart(2, '0');
    const period = hour < 12 ? 'AM' : 'PM';
    const date = skipped || dismissed ? 'Tomorrow, Tue, Dec 1' : 'Today, Mon, Nov 30';
    const title = ringing ? 'Vibrating now' : 'Next alarm';
    const main = disconnected ? 'Connect strap' : ringing ? 'Stop vibration' : skipped ? 'Undo skip' : off ? 'Turn on schedule' : 'Skip today';

    for (const screen of screens) {
      const device = screen.querySelector('[data-device]');
      device.textContent = disconnected ? 'Strap disconnected' : 'WHOOP connected';
      device.parentElement.dataset.connected = String(!disconnected);
      device.parentElement.setAttribute('aria-label', disconnected ? 'Connect WHOOP' : 'Disconnect WHOOP');
      screen.querySelector('[data-heading]').textContent = title;
      const time = screen.querySelector('[data-time]');
      time.querySelector('strong').textContent = disconnected ? 'Unavailable' : off ? 'Off' : clock;
      time.querySelector('span').textContent = period;
      time.querySelector('span').hidden = disconnected || off;
      time.dataset.word = String(disconnected || off);
      screen.querySelector('[data-date]').textContent = disconnected ? 'Connect to read alarm' : off ? '' : date;
      screen.querySelector('[data-schedule]').textContent = off ? 'Schedule off' : 'Weekdays';
      const scheduleTime = screen.querySelector('[data-schedule-time]');
      if (scheduleTime) scheduleTime.textContent = clock + ' ' + period;
      const week = screen.querySelector('.alarm-week');
      if (week) {
        week.dataset.skipped = String(skipped);
        week.dataset.off = String(off);
        week.querySelector('[data-today]').setAttribute('aria-label', skipped ? 'Monday, skipped today' : 'Monday');
      }
      const toggle = screen.querySelector('[data-toggle]');
      const hasScheduleSwitch = toggle.getAttribute('role') === 'switch';
      if (hasScheduleSwitch) {
        toggle.setAttribute('aria-checked', String(!off));
      } else {
        toggle.textContent = off ? 'Turn on' : scheduleTime ? 'Turn off schedule' : 'Turn off';
      }
      toggle.disabled = disconnected || ringing;
      const skipButton = screen.querySelector('[data-action="main"]');
      skipButton.hidden = dismissed;
      skipButton.disabled = hasScheduleSwitch && off;
      screen.querySelector('[data-main-label]').textContent = skipButton.disabled ? 'Skip today' : main;
      screen.querySelector('[data-action="edit"]').disabled = disconnected || ringing;
      screen.querySelector('[data-live]').textContent = skipped ? 'Skipped today. Weekday schedule stays on.'
        : dismissed ? 'Vibration stopped. Weekday schedule stays on.' : '';
    }
  }

  root.addEventListener('click', (event) => {
    const action = event.target.closest('button[data-action]')?.dataset.action;
    if (action === 'connection') {
      state.scenario = state.scenario === 'Disconnected' ? 'Scheduled' : 'Disconnected';
    } else if (action === 'edit') {
      field.value = state.wakeTime;
      editor.showModal();
      return;
    } else if (action === 'cancel') {
      editor.close();
      return;
    } else if (action === 'save') {
      if (!field.reportValidity()) return;
      state.wakeTime = field.value;
      editor.close();
    } else if (action === 'toggle') {
      state.scenario = state.scenario === 'Schedule off' ? 'Scheduled' : 'Schedule off';
    } else if (action === 'main') {
      if (state.scenario === 'Vibrating') state.scenario = 'Dismissed';
      else if (state.scenario === 'Scheduled') state.scenario = 'Skipped today';
      else state.scenario = 'Scheduled';
    } else {
      return;
    }
    render();
  });
})();
