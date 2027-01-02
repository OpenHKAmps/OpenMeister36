import 'package:material_ui/material_ui.dart';

import '../amp/gm36.dart';
import 'guide_search.dart';

/// Offline help for the 36 W model. Keep its manual references, controller
/// caveats and beta commands independent of the Deluxe 40 guide.
class Gm36Guide extends StatelessWidget {
  const Gm36Guide({super.key});

  @override
  Widget build(BuildContext context) =>
      GuideSearch(title: 'GM36 guide', topics: _topics);
}

final _topics = [
  const GuideTopic(
    'GrandMeister 36',
    'OpenMeister36 · GM36 Beta',
    'Use APP to edit a library on this device. AMP targets a simulator or the selected amplifier. The beta can send physical MIDI commands that change sound, power, settings and stored presets. No real GM36 has been verified. Start with APP or Simulator for offline practice without audio.',
  ),
  const GuideTopic(
    'Find a MIDI control',
    'GrandMeister 36 manual 1.4 · §8.2',
    'Search by name or type a controller number such as 31, CC31 or CC #31. The 25 rows below describe amp controls. Selector boundaries and switch polarity are provisional.\n\n'
        'Use section 8.2 for the MIDI chart. Section 8.3 describes factory reset, which can erase all 128 presets.',
  ),
  const GuideTopic(
    'Reveal Simulator',
    'OpenMeister36 · Offline practice',
    'Open Global Settings. If you see the small popover, tap MIDI channel for more options. Choose MIDI connection. With focus outside a text field, type simsim and press Enter on a keyboard. Choose Simulator, then AMP. Transfer replaces the simulator bank immediately. Use Compare first to inspect differences. Simulated results cannot establish hardware behavior.',
  ),
  const GuideTopic(
    'Wired MIDI and amp detection',
    'OpenMeister36 · Connection',
    'Choose Connect amp. Connect the interface output to the amp input, and MIDI Out/Thru on the amp to the interface input. Avoid MIDI Thru loops. Both directions must pass SysEx. A complete bank is 4,108 bytes.\n\n'
        'MIDI open means the interface is available. The editor needs both a requested tone and a settings reply to confirm a GM36 on a wired pair. A firmware reply alone cannot enable commands.',
  ),
  const GuideTopic(
    'Connection lost or a recovered draft',
    'OpenMeister36 · MIDI recovery',
    'Automatic retries check the connection without repeating writes. If a check pauses, wait for the current operation to finish and check the Store light. After the last attempt, check the cables and ports, then choose Retry.\n\n'
        'A recovered Monitor draft can block output even when the GM36 is connected. With an editable library already selected, tap Store in AMP, switch to APP and choose a destination. Then choose Read current tone in Global Settings to replace the draft with the amp sound.',
  ),
  const GuideTopic(
    'Which preset is playing?',
    'OpenMeister36 · AMP display',
    'Read current tone refreshes the sounding controls. Read GM36 bank gets the 128 stored sounds. A tone can change without changing its slot. SLOT UNKNOWN means the editor cannot establish the slot. A reported bank and letter can be a hint. Check the destination before storing.\n\n'
        'AMP names come from a matching saved APP slot or an unambiguous protected reference. An unread bank or conflicting names can leave only the bank and letter. A matching name cannot prove which program is playing.',
  ),
  const GuideTopic(
    'Preview or recall an AMP preset',
    'OpenMeister36 · Preset selection',
    'In AMP, PRESET and A–D recall immediately, even with Live edits off. BANK only stages a bank. A recall ends Live edits, replaces unsaved changes and can change volume or power. Check the cabinet and make sure the physical Store light is off.\n\n'
        'To browse silently, tap the red name display, choose a slot and select Preview. The arrows and A–D stay local until you use Read current tone. To recall from the list, choose Recall instead. If Store is armed, a program change can overwrite a preset. Recall needs a current tone and a speaker jack signal. Check both ends of the speaker cable.',
  ),
  const GuideTopic(
    'Chrome and Web MIDI',
    'OpenMeister36 · Browser',
    'Use desktop Chrome on HTTPS or localhost. Allow MIDI including SysEx. Check site permissions if blocked. Save work and close any other editor tab before retrying. Browser libraries stay with the site and browser profile. Export them before clearing site data.',
  ),
  const GuideTopic(
    'Wireless MIDI with WMI-1',
    'OpenMeister36 · Native monitoring',
    'Join the already configured module network or the same trusted router. Close competing bridge clients and check the module address in MIDI connection. A wireless announcement or TCP link does not identify the amp. Request a fresh panel after reconnecting. Direct WMI-1 connections are unavailable in the browser.',
  ),
  const GuideTopic(
    'Browse banks and adjust dials',
    'OpenMeister36 · Editor',
    'Use BANK to browse, then choose A–D to select the slot. A blinking letter marks a pending bank. Browsing alone sends no program change. PRESET steps from the displayed position. Both controls wrap at the ends. Tap either red name display to open the preset list.\n\n'
        'Drag up or right to increase a dial. Double-tap it or press Home when focused to return to minimum. A single step on a 256-position level can leave the rounded percentage unchanged. Show Values starts on and remembers your choice on this device.',
  ),
  const GuideTopic(
    'Keyboard shortcuts and preset names',
    'OpenMeister36 · Editor',
    'Use Tab to focus a control. Arrow keys adjust a dial. Enter or Space activates a button. Shift + Enter performs a hold where available. In the preset list, use arrows to move, Enter to choose and Escape to close.\n\n'
        'In a writable APP library, hold the preset name or author for three seconds or focus it and press Shift + Enter. Press Return to save the text. Names and credits stay in APP.',
  ),
  const GuideTopic(
    'Store a sound or copy it to another slot',
    'OpenMeister36 · APP and AMP',
    'In a writable APP library, hold Store for three seconds to save the current slot. In AMP, holding Store requires a known slot. For an unknown slot or a different destination, tap Store once. This captures the tone and turns off Live. Choose APP or AMP. While Store is on, BANK and PRESET browse destinations. Choose A–D or a list entry to continue. Tap Store again or move a knob to cancel.\n\n'
        'MIDI Learn is the amp’s Store mode. Simulator saves directly. On a wired amp, two matching bank reads create a protected backup. Review the destination and any change to its stored Power Soak level, then tap Store to overwrite that slot. With Compare on and a known slot, tapping Store captures the saved tone. An ordinary Store saves each bypassed effect at zero. Enable Modulation, Delay or Reverb first to keep its level.',
  ),
  const GuideTopic(
    'Revert and Redo a tone edit',
    'OpenMeister36 · Editor',
    'Revert is between Store and Compare below the A–D switches. Hover or hold to preview changes. Tap Revert to undo them and Redo to put them back. Live sends these changes to the amp. Neither action stores a preset.\n\n'
        'The button is disabled during Store or Compare and when no changes can be reversed. Save before switching slots. Revert cannot recover an overwritten bank.',
  ),
  const GuideTopic(
    'Compare a tone and its saved settings',
    'OpenMeister36 · Editor',
    'Tap Compare to see saved values. If the amp gives no position, choose a preset for comparison. A reported position or manual choice is a temporary reference. It cannot confirm the sounding preset. Store is disabled until you exit this comparison. Orange rings mark differences. Dials, tone switches and tempo editing are locked while you view the reference. Tap Compare again to return to your edit. Mute remains a separate output control.\n\n'
        'If a stored AMP slot differs from a previous backup on this connection, Compare shows the earlier tone. Verify the amp first. Another head can use the same ports.',
  ),
  const GuideTopic(
    'Resolve a changed AMP slot',
    'OpenMeister36 · Compare and Store',
    'If a stored AMP slot has drifted from the earlier backup, choose which version to keep before holding Store for three seconds. Check the slot and Compare light.\n\n'
        'Compare off copies the stored AMP tone to the same slot in the editable APP library after saving a local backup. With Compare on, holding Store restores the earlier slot immediately in Simulator. A physical restore requires review.',
  ),
  const GuideTopic(
    'Compare two banks',
    'OpenMeister36 · Library tools',
    'Hold Compare for three seconds. With an amp or simulator connected, this reads the bank once and compares it with the saved APP library. Offline, choose another library. Save any edits you want included.\n\n'
        'In Global Settings, Compare stored bank with APP reuses the last snapshot without another read. Choose Read GM36 bank first to refresh it. Compare Memories shows AMP or the active library on the left and the other memory on the right. Use the info button to check which fields are compared. Search by slot (#128), bank position (32D), name, author, control or value. Expand a preset to see only the differences. A single match opens automatically.',
  ),
  const GuideTopic(
    'Compare Memories filters and colors',
    'OpenMeister36 · Library and AMP',
    'Compare Memories is read-only. A green up arrow means the value on the right is higher. A red down arrow means lower. Hover or press and hold to see the difference. Levels use native precision even when percentages match. Show exact values is on by default. Turn it off to hide the stored steps beside the percentages.\n\n'
        'Noise Gate, Boost and FX loop show gray for Off and blue for On. Channel changes and switches to or from Silent have no direction.\n\n'
        'Use All changes to filter by Increased, Decreased and Other. Open All controls to choose Amp (including Boost and Noise Gate), EQ, Effects (including FX loop), Power Soak or Details (names, authors and reserved bits). Fields must match both filters. Search the remaining slots. Expand all and Collapse all affect only matching slots.',
  ),
  const GuideTopic(
    'AMP backup and restore',
    'OpenMeister36 · Recovery',
    'Select AMP and tap Backup Selected Memory. The editor reads all 128 stored presets twice and saves a protected backup after two matching reads. Unsaved tone changes and global settings are excluded. Use Share → Original backup to export the original SysEx bytes. A duplicate is an editable conversion.\n\n'
        'A transfer can overwrite many slots. Select the source library in APP and hold Compare first. Transfer replaces the simulator bank immediately. On a wired amp, choose Transfer APP Memory to AMP. Check the destination and changed slots, then tap Restore. Identical slots are skipped.',
  ),
  const GuideTopic(
    'Why is a transfer blocked?',
    'OpenMeister36 · Wired beta',
    'A physical Store or bank transfer first saves two matching bank reads. The review shows each Power Soak change by slot, with the saved level first and the proposed level second. A change to reserved bits blocks the whole plan. Use a compatible backup or Store individual presets to preserve the destination’s reserved bits.\n\n'
        'Check the destination and tap Store for one slot. For a wired bank transfer, check the changed slots and tap Restore. The editor rechecks the bank and verifies each changed slot and the final bank.',
  ),
  const GuideTopic(
    'Interrupted transfer and recovery',
    'OpenMeister36 · Global Settings → Transfer history',
    'Stop transfer cannot undo completed writes. Keep the protected backup. Reconnect to the same amp and ports. Open Transfer history and select the record to compare a fresh bank read with the original and intended settings.\n\n'
        'Applied matches the intended result. Unchanged matches the original. Conflicts match neither. Check any uncertain slot before planning another write. Opening a record never retries or rolls back the transfer.',
  ),
  const GuideTopic(
    'Live controls and audition',
    'OpenMeister36 · Wired beta',
    'Turn down Master, check the physical Store light is off and leave other controllers idle. In AMP, Monitor keeps tone edits local. Save any draft first. Enabling Live edits in Global Settings drops unsent changes and starts from the amp tone. The 21 Live controls change the sound without storing a preset.\n\n'
        'With Live enabled, tapping Audition APP slot sends the APP tone directly and can change channel volume immediately. It skips power and any shared power amp EQ controls. An interruption can leave some changes applied. Mute, pedals, recall, power, settings and transfers have separate controls even with Live off.',
  ),
  const GuideTopic(
    'Why are Live edits disabled?',
    'OpenMeister36 · Global Settings',
    'Select AMP, exit Compare and finish or cancel Store. Use the same wired interface with one input and one output. Split ports and recognized wireless routes support monitoring only. Turn off MIDI Learn on the amp. Save any recovered draft, then choose Read current tone.\n\n'
        'Match APP MIDI channel to the AMP receive channel unless AMP Omni is on. Changing either local MIDI option stops Live. Check both the connection status and the selected memory before trying again.',
  ),
  const GuideTopic(
    'Amp menus, test mode and power failure',
    'OpenMeister36 · Connection',
    'If the amp reports an open MIDI menu or global menu, test mode or power failure, Live turns off. Check the amp and wait for the status to clear before enabling Live again.',
  ),
  const GuideTopic(
    'Global Mute and Speaker Off',
    'OpenMeister36 · AMP output',
    'In APP, Global Mute stays local. In AMP it can change the output with Live off. A tap checks the mute setting, sends the requested change if needed and checks it again. There is no confirmation dialog. Sending mute or unmute stops Live.\n\n'
        'Mute is separate from Power Soak. An amp channel or volume change or a restart can clear mute. Check the output level before unmuting.',
  ),
  const GuideTopic(
    'Library import and export',
    'OpenMeister36 · Files',
    'Use .gm36memory for a library, .gm36 for a text bank, .gmp for one preset and .syx for a complete GM36 bank report. Check the source model before importing text files. The official iPad app on Mac opened and exported one test library. Exchange on a physical iPad remains untested.\n\n'
        'Choose Library → + (Add library) → Import and select a .gm40memory file. Review Power Soak. 20 W becomes 18 W and 40 W becomes 36 W. Choose Import copy to add the library or Cancel to add nothing. The file and amp stay unchanged.\n\n'
        'A single .gmp preset goes into slot 1 of a new library. To export one sound, Store any edits, choose Share → Active preset and check Saved slot.',
  ),
  const GuideTopic(
    'Preset catalogue and protected libraries',
    'OpenMeister36 · Libraries',
    'Tap + and choose Preset catalogue. Use Choose bank for a local file or Download for the optional community bank. The file check identifies the expected bytes. Its manufacturer provenance is unconfirmed.\n\n'
        'On a verified wired GM36, tap Read factory presets from amp to add all 128 factory tones without changing your stored presets. This feature has only been tested in simulation.\n\n'
        'The catalogue adds a protected reference and keeps your current selection. A lock marks a protected library. Choose Edit and duplicate it to make a writable copy.',
  ),
  const GuideTopic(
    'Manage presets and save drafts',
    'OpenMeister36 · Libraries → Edit',
    'Choose Manage presets on the destination. Drag a sound across or tap a source and then its destination. Copy replaces one slot. Moving within a destination shifts intervening entries. Use Copy to… or Move to… for a distant slot.\n\n'
        'Edits apply immediately to the draft. Insert and Duplicate push slot 128 out of the list. Use Undo in the library tools before saving to reverse one edit at a time in the visible destination. Discard drops all pending drafts. Save As creates a new copy of the current destination and also saves other pending destinations. Check the complete list before saving.',
  ),
  const GuideTopic(
    'Export or delete several libraries',
    'OpenMeister36 · Libraries → Select',
    'Check the libraries, then choose Export or Delete. Desktop and web export multiple libraries as a ZIP. Extract the ZIP before importing its files. Mobile uses the share sheet.\n\n'
        'The active, starting and protected libraries are export-only in this view. Deletion keeps a protected recovery copy. Duplicate that copy to edit it again.',
  ),
  const GuideTopic(
    'Channel, gain and boost',
    'GrandMeister 36 manual 1.4 · §§2.1, 3, 8.1',
    'Clean, Crunch, Lead and Ultra have separate settings. The English channel description also calls Crunch “Drive”. Gain sets preamp drive. Boost emphasizes different frequencies for each channel. Balance presets with channel Volume. Master stays under physical control.\n\n'
        'A physical knob may be far from its saved position. Moving it changes the sound. The Store light indicates when a knob reaches the stored value.',
  ),
  const GuideTopic(
    'EQ, resonance and presence',
    'GrandMeister 36 manual 1.4 · §§3, 5 · OpenMeister36 settings',
    'Bass, Mid and Treble interact in the preamp. Resonance shapes the low end and Presence shapes the high end of the power amp. In global EQ mode, Resonance and Presence stay the same across preset changes.\n\n'
        'In APP and Simulator, Keep EQ across presets is local. Use Read amp settings to check the real amp. Gray rings mark shared controls.',
  ),
  const GuideTopic(
    'FX Access and modulation',
    'GrandMeister 36 manual 1.4 · §4 · OpenMeister36 editor',
    'FX Access assigns the front panel controls to delay and modulation. Mod Type has four quarters. Turn clockwise to increase speed within Chorus, Flanger, Phaser or Tremolo. Intensity blends in the effect. Turn it fully down to bypass modulation.\n\n'
        'In the editor, select the effect separately from its speed. Each effect has 64 speed steps. Changing the type keeps the speed position.',
  ),
  const GuideTopic(
    'Delay and tap tempo',
    'GrandMeister 36 manual 1.4 · §§2.3, 4, 8.2 · OpenMeister36 editor',
    'Delay Level sets the strength of repeats. Feedback changes how long they continue. Time sets the interval from 51 to 1360 ms. Tap the red BPM display to enter 44–1176 BPM. The editor uses 256 delay positions, so a 500 ms tap displays as 498 ms. An external MIDI controller using CC 4 has 128 positions.\n\n'
        'Tap at least twice in the editor. It averages up to four intervals. A pause of two seconds starts a new series. A change over 25% from the average uses the latest interval immediately. On the FSM-432, tap twice with delay active.',
  ),
  const GuideTopic(
    'Reverb, noise gate and FX loop',
    'GrandMeister 36 manual 1.4 · §§4, 6 · OpenMeister36 editor',
    'Reverb stays available with FX Access on or off. Raising Reverb also lengthens its decay. Moving Modulation Intensity, Delay Level or Reverb above zero in the editor enables that effect. Turning the level fully down bypasses it. Tap the effect switch to bypass it without moving the knob.\n\n'
        'On the wired connection, if an incoming level conflicts with its switch, the editor can request fresh settings without sending a switch change. Noise Gate reduces noise between notes. Its switch is programmable. The rear Hard/Soft knob sets the response. FX Loop switches the serial Send and Return path.',
  ),
  const GuideTopic(
    'Power Soak and speaker output',
    'GrandMeister 36 manual 1.4 · §§5–6 · OpenMeister36 settings',
    'The GM36 runs at 36 W with attenuation off. Other settings are 18 W, 5 W, 1 W and Speaker Off. The manual describes automatic Speaker Off when the plug is absent at the amp. Red Box remains available. Switching between 36 W and 18 W affects its level.\n\n'
        'The jack indication is provisional. It cannot confirm a cabinet at the other end. Check both ends of the speaker cable. After a jack change, choose Read current tone. Check that the physical Store light is off. In Set amplifier Power Soak, selecting a level applies it immediately. Without a positive jack signal, only Speaker Off is available.',
  ),
  const GuideTopic(
    'Missing Global Power Soak or firmware',
    'OpenMeister36 · Global Settings',
    'GM36Remote 1.1.0 shows Global Power Soak for firmware 1.0 or later. OpenMeister36 needs both amp settings and a matching wired firmware reply. A connected amp can lack a firmware reading. Physical support remains unverified.\n\n'
        'Global Power Soak shares one setting across presets. Turning it off returns to the individual preset settings and can change the output immediately. Both directions require a jack indication. Check the cabinet and make sure the physical Store light is off before switching modes.',
  ),
  const GuideTopic(
    'FSM-432 footswitch and preset banks',
    'GrandMeister 36 manual 1.4 · §§2.2–2.4',
    'The 128 slots form 32 banks of four. The flashing bank number is pending until you select A, B, C or D. Bank 1 holds presets 1–4 and bank 32 holds 125–128. Store on the physical amplifier can turn the next program selection into a write. We tested simulated MIDI messages. A physical FSM-432 remains untested.',
  ),
  const GuideTopic(
    'Expression pedal and soft controls',
    'GrandMeister 36 manual 1.4 · §8.2',
    'Check the controller assignment and the APP MIDI channel. Soft volume uses CC 7 and soft gain uses CC 20. Direct volume and gain use CC 57 and CC 56. The pedal response curve is unverified. External messages can change the sound independently of Live.\n\n'
        'In Global Settings → Expression pedals, drag to stage a value on a verified wired connection. Check the channel and position. Tapping Send 64, for example, sends position 64 immediately. The editor cannot read back the pedal position.',
  ),
  const GuideTopic(
    'MIDI channel and Omni',
    'GrandMeister 36 manual 1.4 · §§2.2, 6, 8.1 · OpenMeister36 settings',
    'A standard five-pin MIDI cable fits the MIDI input. With Omni off, match sender and receiver channels. Avoid feeding MIDI Out/Thru back into the input. The APP MIDI channel selects the outgoing channel and filters incoming messages. APP Omni accepts all incoming channels. MIDI channel numbers are independent of the four amp channels.\n\n'
        'Reset APP defaults affects local options only. In Edit amplifier settings, tap Apply changes to send the MIDI channel and Omni setting. The Global EQ switch changes the amp directly. Under Review amp defaults, choosing Channel 1 with Omni on or Global EQ off applies that default immediately. If Global Power Soak is available, check the cabinet before selecting Global Power Soak off. The change applies immediately. Groups already at their defaults are disabled.',
  ),
  for (final parameter in gm36Parameters)
    GuideTopic.controller(
      parameter,
      parameter.choices.isEmpty
          ? 'GrandMeister 36 manual 1.4 · §8.2'
          : 'GM36 manual 1.4 §8.2 · Provisional ranges',
      note: _controllerNote(parameter.cc),
    ),
];

String? _controllerNote(int cc) => switch (cc) {
  1 || 28 || 29 => 'Setting the level to zero bypasses this effect.',
  4 =>
    'Delay spans ${gm36DelayMsForRaw(0)}–${gm36DelayMsForRaw(127)} ms. Intermediate steps use a linear estimate.',
  7 => 'Soft volume is a performance control. CC 57 adjusts channel volume directly. The pedal response curve is unverified.',
  9 => 'Mute can clear when the amp channel or volume changes or the amp restarts. Speaker Off is separate.',
  12 => 'Within each sector the rate increases. Use CC 26 to change speed for the active effect.',
  20 => 'Soft gain is separate from direct gain on CC 56. The pedal response curve is unverified.',
  24 || 25 => 'Global power amp EQ can override the preset value.',
  26 => 'Changes speed within the modulation effect selected by CC 12.',
  30 => 'Silent means Speaker Off. The GM36 manual gives five sectors without exact boundaries. These ranges are inferred. The display cannot confirm physical output.',
  31 => 'Selects the preamp channel within a sound. MIDI routing is separate.',
  52 || 53 || 54 => 'A zero effect level still bypasses the effect. Independent bypass states are not represented in the candidate preset format.',
  55 => 'Switches the serial effects path through Send and Return.',
  56 => 'Direct gain. CC 20 controls soft gain.',
  57 => 'Direct channel volume. Master stays under physical control.',
  63 => 'The rear Hard/Soft knob has no documented MIDI assignment.',
  _ => null,
};
