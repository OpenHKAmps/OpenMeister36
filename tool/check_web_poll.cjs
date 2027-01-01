// Exercise the compiled app through the actual Web MIDI adapter. This code
// runs before any app script, with synthetic ports in a disposable context.
const assert = require('node:assert/strict');

function installMidiFixture({ hint = 1, speaker = false } = {}) {
  const state = window.fixture = { access: [], programs: [], panels: 0, reports: 0, factory: 0, unexpected: [] };
  const port = id => ({
    id, name: 'Synthetic duplex', manufacturer: 'OpenMeister', state: 'connected',
    async open() { return this; },
    async close() { return this; },
  });
  const input = port('fixture-in');
  const output = port('fixture-out');
  Object.defineProperty(navigator, 'requestMIDIAccess', {
    value: async options => {
      state.access.push(options.sysex);
      return {
        sysexEnabled: true,
        inputs: new Map([[input.id, input]]),
        outputs: new Map([[output.id, output]]),
      };
    },
  });

  function reply(bytes) {
    input.onmidimessage({ timeStamp: performance.now(), data: Uint8Array.from(bytes) });
  }
  function report(command, payload) {
    const body = [0xf0, 0, 0x20, 0x44, 0, 0x10, 0, 6, 0, command, ...payload];
    reply([...body, body.reduce((xor, b) => xor ^ b, 0) & 127, 0xf7]);
  }
  output.send = bytes => {
    if (bytes.join() === '240,126,127,6,1,247') {
      reply([240, 126, 0, 6, 2, 0, 32, 68, 16, 0, 5, 0, 49, 46, 48, 48, 247]);
    } else if (speaker && bytes.length === 2 && bytes[0] === 0xc0) {
      hint = bytes[1];
      state.programs.push(hint);
    } else if (bytes[7] === 5 && bytes[9] === 0 && bytes[10] === 127) {
      state.panels++;
      const tone = Array(32).fill(0);
      tone[15] = 65; // Distinguish the connected Reverb level from APP defaults.
      report(0x40, [127, 127, hint, ...tone]);
    } else if (bytes[7] === 5 && bytes[9] === 0x10) {
      const respond = () => {
        state.resume = null;
        state.reports++;
        report(0x50, [16, 0, 0, speaker ? 1 : 0]);
      };
      // The first report completes setup. Hold only a scheduled health
      // check so even a single in-flight UI frame is observable.
      if (state.hold) {
        state.hold = false;
        state.resume = respond;
      } else {
        respond();
      }
    } else if (bytes.join() === '240,0,32,68,0,16,0,5,0,17,16,247') {
      state.factory++;
      report(0x51, Array(4096).fill(0));
    } else {
      state.unexpected.push([...bytes]);
    }
  };
}

async function checkWebPoll(context, href) {
  const page = await context.newPage();
  page.setDefaultTimeout(12000);
  const errors = [];
  page.on('pageerror', error => errors.push(error.message));
  let loads = 0;
  page.on('load', () => loads++);
  await page.addInitScript(installMidiFixture);
  await page.goto(href);
  await page.locator('#instance').waitFor({ state: 'detached' });
  const button = name => page.getByRole('button', { name, exact: true });
  await button('Enable accessibility').evaluate(el => el.click());
  const snapshot = () => page.locator('body').ariaSnapshot();
  const paint = () => page.evaluate(() => new Promise(resolve =>
    requestAnimationFrame(() => requestAnimationFrame(resolve))));
  const holdPoll = async () => {
    await page.evaluate(() => { window.fixture.hold = true; });
    await page.waitForFunction(() => !!window.fixture.resume);
    await paint();
  };
  const answer = async () => {
    await page.evaluate(() => window.fixture.resume());
    await paint();
  };

  await button('Connect amp').click();
  // Opening the Web MIDI adapter can emit a topology notification. Allow
  // the normal debounced recheck, without pressing Retry or connecting again.
  await page.waitForFunction(() => window.fixture.reports > 0);
  await paint();
  assert.match(await snapshot(), /GM36 connected Firmware 1\.00/);
  const dial = page.getByRole('slider', { name: 'Reverb level' });
  const initial = await dial.getAttribute('aria-valuetext');
  assert.match(initial, /65 of 255/);

  // Keep one pointer down throughout the check. Replacing the control would
  // cancel the gesture even if it were visible again by the next click.
  const box = await dial.boundingBox();
  const x = box.x + box.width / 2;
  const y = box.y + box.height / 2;
  const dragUp = async distance => {
    await page.mouse.move(x, y - distance, { steps: 5 });
    await paint();
    return dial.getAttribute('aria-valuetext');
  };
  await page.mouse.move(x, y);
  await page.mouse.down();
  const before = await dragUp(11);
  assert.notEqual(before, initial);
  await holdPoll();
  // Probe the held frame directly, before Playwright can retry after timeout.
  assert.equal(await dial.isVisible(), true, 'Reverb disappeared during a status poll');
  assert.doesNotMatch(await snapshot(), /Reading AMP|progressbar/);
  const during = await dragUp(26);
  assert.notEqual(during, before);
  await answer();
  assert.equal(await dial.getAttribute('aria-valuetext'), during);
  const edited = await dragUp(40);
  await page.mouse.up();
  assert.notEqual(edited, during);

  // A second poll must not turn a background check into a manual read,
  // steal a click from a settings button or close the user's dialog.
  await page.getByRole('button', { name: /^global settings$/i }).click();
  await button('Recheck speaker jack').waitFor();
  await holdPoll();
  assert.doesNotMatch(await snapshot(), /Checking speaker jack|Reading amp settings/);
  for (const name of ['Recheck speaker jack', 'Read current tone', 'Read amp settings']) {
    assert.equal(await button(name).isEnabled({ timeout: 500 }), true, name);
  }
  await answer();
  await button('Close settings').click();
  await dial.waitFor();
  assert.match(await snapshot(), /GM36 connected/);
  assert.equal(await dial.getAttribute('aria-valuetext'), edited);
  assert.equal(loads, 1, 'Browser reloaded the editor');
  await button('Library').click();
  await button('Add library').click();
  await page.getByRole('menuitem', { name: 'Preset catalogue' }).click();
  assert.equal(await page.evaluate(() => window.fixture.factory), 0);
  const read = button('Read factory presets from amp');
  await read.click();
  await page.getByText(/added to Libraries/).first().waitFor();
  await read.click();
  await page.getByText(/reference is already/).first().waitFor();
  const state = await page.evaluate(() => window.fixture);
  assert.equal(state.factory, 2);
  console.log('Explicit factory read and duplicate detection passed.');
  assert.deepEqual(state.access, [true]);
  assert.ok(state.panels >= 1 && state.reports >= 3);
  assert.deepEqual(state.unexpected, []);
  assert.deepEqual(errors, []);
  await page.close();
  console.log('Synthetic GM36 kept Reverb and Global Settings usable across two status polls.');
}

// Fresh route with a speaker-jack report and an initial 1B panel hint.
// Only this fixture accepts Program Change, and only on MIDI channel 1.
async function checkWebRecall(context, href) {
  const page = await context.newPage();
  page.setDefaultTimeout(12000);
  const errors = [];
  page.on('pageerror', error => errors.push(error.message));
  await page.addInitScript(installMidiFixture, { hint: 1, speaker: true });
  await page.goto(href);
  const button = name => page.getByRole('button', { name, exact: true });
  await button('Enable accessibility').evaluate(el => el.click());
  await button('Connect amp').click();
  await page.waitForFunction(() => window.fixture.reports > 0);
  await button('Preset slot AMP 1B').waitFor();
  assert.match(await page.locator('body').ariaSnapshot(), /GM36 connected Firmware 1\.00/);

  async function recall(control, selected, programs) {
    const before = await page.evaluate(() => window.fixture.panels);
    await button(control).click();
    await button(selected).waitFor();
    const state = await page.evaluate(() => window.fixture);
    assert.deepEqual(state.programs, programs);
    assert.ok(state.panels >= before + 2, 'Recall requires two panel readbacks');
    assert.deepEqual(state.unexpected, []);
    assert.equal(await page.getByRole('dialog').count(), 0);
  }

  await recall('PRESET UP', 'Preset C Selected', [2]);
  await button('BANK UP').click();
  await button('Preset C Pending, bank 2').waitFor();
  assert.deepEqual(await page.evaluate(() => window.fixture.programs), [2]);
  await recall('Preset D', 'Preset D Selected', [2, 7]);
  assert.deepEqual(errors, []);
  console.log('PRESET UP recalled 1C directly. BANK UP staged 2C and D recalled 2D.');
}

module.exports = { checkWebRecall, checkWebPoll };
