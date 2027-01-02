# GrandMeister 36 Remote parity

This is the functional specification for OpenMeister36 Beta. The row IDs follow [OpenMeister40 beta.3](https://github.com/OpenHKAmps/OpenMeister40/blob/v1.0.0-beta.3/docs/parity.md) so reviewers can compare the two editors. Use the [GM36 controller chart](gm36-parameters.md) and [GM36Remote evidence](research.md) for model behavior. OpenMeister adds features such as Revert, offline search and transfer recovery.

**Beta includes wired writes.** Physical GM36 testing, exchange on a physical iPad and pixel matching remain open. The reference app is [GrandMeister 36 Remote](https://apps.apple.com/us/app/grandmeister-36-remote/id821492063). Its static code and resources establish only what was inspected in that build.

**Reading the matrix.** Each row describes what the software should do and links to its implementation or tests. *Simulated* uses generated MIDI or an injected driver. *Partial* identifies a missing capability or external dependency. *Separate* belongs to another product. See [verification](verification.md) for actual test runs, builds and limits, and [backlog](backlog.md) for open checks.

## Editor

| ID | Acceptance | Coverage and limits |
| --- | --- | --- |
| E01 | Fit the title, Info, Library, two red displays, effects, channel, indicators and bank strip on the 1024 × 748 panel. | [Visual fixtures](../test/goldens/README.md) cover APP and AMP Compare. GM36 uses cyan labels, its own change marker and 18 W and 36 W positions. Artwork is independent. The [connection bar test](../test/gm36_connection_test.dart) checks that the centered wordmark stays at 214 × 50 when visible. |
| E02 | Switch Clean, Crunch, Lead and Ultra. Adjust Gain, channel Volume and Boost. Leave Master on the head. | [Editor](../test/gm36_editor_test.dart) and [session](../test/gm36_session_test.dart) tests exercise the controls. Channel memory on the amp remains unverified. |
| E03 | Edit Bass, Mid, Treble, Presence and Resonance. Gray the shared Presence and Resonance rings with Global EQ. | [Workstation](../test/gm36_workstation_test.dart) and [settings](settings.md) separate local options from amp reports. |
| E04 | Toggle Reverb, FX Loop and Noise Gate. Adjust Reverb Level and reconcile effect bypass. | [Effect tests](../test/gm36_effect_status_test.dart) cover the delayed settings read. Rear Hard/Soft has no documented MIDI assignment. |
| E05 | Set Delay Level, Feedback and Time, toggle Delay, enter BPM or tap tempo. | [Dial tests](../test/gm36_editor_test.dart) cover all 256 time positions and the [pointer curve](research.md#delay-dial-geometry). [Tap tests](../test/tap_tempo_test.dart) check averaging and reset. |
| E06 | Choose Chorus, Flanger, Phaser or Tremolo, then adjust Rate and Intensity and toggle bypass. | [Native value tests](../test/gm36_workstation_test.dart) check 64 speed positions per type and all eight effect switch combinations. |
| E07 | Start with Show Values on. Display percentages and delay milliseconds and remember the choice. | [Display preferences](../test/display_preferences_test.dart) and [input tests](../test/gm36_editor_input_test.dart). Rounded readings may repeat between steps. |
| E08 | Show whether APP or AMP owns the draft. Preview locally, Revert or Redo edits and audition a draft deliberately. | [Revert](../test/gm36_revert_editor_test.dart) and [device controls](device-controls.md) distinguish Monitor from Live. Audition is simulated. |
| E09 | Open either text display to browse 128 numbered rows with names, authors and a selection highlight. | [Picker tests](../test/gm36_editor_input_test.dart) include keyboard selection, cancellation and input isolation. |
| E10 | Hold a writable APP name or author for three seconds and save with Return. Keep text local. | [Editing](editor.md) and [metadata tests](../test/gm36_manage_metadata_test.dart). AMP labels require matching saved data. |
| E11 | BANK stages the current letter. A–D selects in that bank. PRESET steps from the displayed position. Both wrap and stage destinations during local Store. | [Faceplate tests](../test/gm36_faceplate_controls_test.dart) cover staging. An identified panel position can anchor navigation. Without a usable position, open the list. A hint alone cannot select a Store destination. |
| E12 | Explain controls in context. Search the offline guide by topic or exact controller. Distinguish reset from preset. Open Feedback without MIDI. | [Guide tests](../test/gm36_guide_test.dart) and [Feedback tests](../test/feedback_button_test.dart) cover search and the [issue chooser](https://github.com/OpenHKAmps/OpenMeister36/issues/new/choose) fallback. |
| E13 | Operate controls using touch, mouse and keyboard. Preserve help, scrolling and usable targets in compact native views. | [Shortcuts](editor.md#keyboard-and-help) and [input tests](../test/gm36_editor_input_test.dart). Physical touch and screen-reader review remain open. See D04 for the web layout. |

## Connection and amplifier

Use [MIDI setup](midi.md) to connect and [command limits](commands.md) to see what each action can send. Firmware identity, the selected interface and fresh GM36 reports answer different questions. An open port alone cannot enable writes.

| ID | Acceptance | Coverage and limits |
| --- | --- | --- |
| H01 | Discover and pair MIDI ports, show connection and stale status, retry three times with a countdown and offer manual Retry. Keep five-second background checks unobtrusive. Show progress for foreground reads without shrinking the panel. | Simulated [discovery](../test/gm36_connection_test.dart) and [route loss](../test/gm36_connection_recovery_test.dart). No replay of pending writes. The [compiled web check](verification.md#connected-editor-checks) covers continuous dragging and settings during delayed replies. [Empty scans](../test/gm36_remote_test.dart) stay in the connection bar until another scan finds a device. |
| H02 | Discover WMI-1 and monitor on an existing direct or shared network. | Partial. [Discovery tests](../test/wmi_scan_test.dart) use synthetic data. Native UDP/TCP only. Wireless and split routes are for monitoring. WMI-1 remains untested. |
| H03 | Reconcile incoming controls, edits, channel changes and effect switches. Stop Live on interruption and read fresh state. | Simulated [Live grants](../test/gm36_native_permit_test.dart), [bypass conflicts](../test/gm36_effect_status_test.dart) and [recovery](../test/gm36_live_recovery_test.dart). Device timing and echoes remain open. |
| H04 | Handle external program and controller messages. Distinguish pedal volume and gain from channel Volume and Gain. | Partial. [Session tests](../test/gm36_command_session_test.dart) and [pedal replay](command-replay.md) cover messages. [Simulated FSM echoes](research.md#program-change-and-the-footswitch) leave the pending program unchanged. No pedal readback. FSM-432 modes, tap coexistence and expression curves require hardware. |
| H05 | Separate APP routing from AMP channel, Omni, Global EQ and Global Power Soak. Apply routing, EQ and available Global Power Soak changes directly. | Simulated [settings reviews](../test/gm36_remote_test.dart) apply the [firmware gate](settings.md#on-the-amplifier) for Global Power Soak. Physical behavior remains open. |
| H06 | Toggle Global Mute with one tap. Check settings first, skip an already satisfied command and verify bypass flags. | Simulated [button tests](../test/gm36_remote_test.dart) and [wire checks](../test/gm36_wired_test.dart) cover CC 9 with Live off. Verify clearing on volume, channel and restart. The lamp shows a verified mute change. If the action turns Live off, a separate message explains it. |
| H07 | Show Speaker Off, 1, 5, 18 and 36 W. Apply the chosen level directly. Keep Global Mute separate. | Simulated [level mapping](../test/gm36_parameters_test.dart) and [dial restrictions](../test/gm36_editor_test.dart). The [jack report](protocol.md#automatic-speaker-off) cannot establish a cabinet connection. |
| H08 | Tap Compare for a read-only reference and return to the draft on exit. Hold to compare all 128 stored presets in [Compare Memories](gm36-catalog.md#compare-all-128-slots). Show exact level values alongside percentages by default. | [Synthetic checks](verification.md#compare-checks) cover reported and chosen references, retained edits, a fresh bank on hold and the Settings snapshot. [Faceplate tests](../test/gm36_faceplate_controls_test.dart) cover the editing lock. Physical verification pending. |
| H09 | Flag changes to stored AMP slots since the last explicit backup for that route. Flag a later change again. | Simulated [drift tests](../test/gm36_drift_test.dart) include changes invisible at CC resolution. No baseline can identify an individual amp by port alone. |
| H10 | Resolve a changed stored slot by holding Store for three seconds. Compare off copies stored AMP to APP. Compare on restores the earlier slot directly in Simulator and opens a review for physical AMP. | Simulated [copy directions](backup-fidelity.md#which-backup-does-compare-use) and [stale selection tests](../test/gm36_remote_test.dart). Recheck route, source, destination and active library. |
| H11 | Tap Store to arm or cancel. Switch memory and select a destination. Hold Store to save a known writable APP slot immediately. | [Store gestures](../test/gm36_editor_input_test.dart) and [destination rules](editor.md#choose-a-store-destination) cover holds, keyboard and cancellation. One confirmation after paired reads lists any change to stored Power Soak. [Synthetic tests](../test/gm36_connection_recovery_test.dart) cover saving a different level. |
| H12 | Protect an APP copy or require matching AMP reads of all 128 slots. Retain the original report and reserved bits. | Simulated [backup checks](../test/gm36_backup_fidelity_test.dart) and [browser export](../test/browser/gm36_catalog.dart) include exact bytes after reload. |
| H13 | Plan the whole transfer, skip identical slots, verify acknowledgements and read back slots and the final bank. | Simulated [bank workflow](../test/gm36_bank_workflow_test.dart) and [transfer](../test/gm36_transfer_test.dart). A reviewed transfer keeps source Power Soak levels and rejects changes to reserved bits. Physical verification remains open. |
| H14 | Check GM36 identity, framing, checksum, addresses, order, unknown fields and incomplete replies. | [Protocol fixtures](../test/gm36_protocol_test.dart), [probe](../test/gm36_probe_test.dart) and [command replay](../test/gm36_command_replay_test.dart) use synthetic evidence. Real timing, firmware and Store indication remain unknown. |
| H15 | [Direct AMP recall](editor.md#browse-banks-and-presets) on PRESET and A–D. Keep list Preview local through subsequent steps. Distinguish external Program Change. | Simulated [session checks](../test/gm36_command_session_test.dart) and [recall requirements](device-controls.md#recall-and-power-soak). Verify navigation and post-recall reports on a physical GM36. |
| H16 | Stop on transfer interruption. Reopen history, compare a fresh bank and show applied, unchanged and conflicting slots without resending. | Simulated [history](../test/gm36_transfer_journal_test.dart) and [interruption tests](../test/gm36_bank_workflow_test.dart). No automatic retry or rollback. |
| H17 | Explain the boundary between amp editing and WMI network setup. | Separate. [Existing network use](midi.md) belongs here. Access point provisioning, client setup and WPS belong to the companion product. |

## Libraries and interchange

| ID | Acceptance | Coverage and limits |
| --- | --- | --- |
| L01 | Create, name, activate and reopen a memory with 128 slots. Import without replacing the active draft. | [Catalog tests](../test/gm36_catalog_test.dart) and [import names](../test/gm36_import_names_test.dart) cover local persistence, duplicate names and protected records. |
| L02 | Manage, rename, duplicate and delete memories. Protect the last writable bank and review batch actions. | [Selection and recovery](../test/gm36_memory_selection_test.dart) and [catalog recovery](../test/gm36_library_recovery_test.dart) cover multiple libraries and failure handling. |
| L03 | Mix sources into independent destination drafts. Drag, tap, move, compare, undo, discard, Save or Save As. | [Manager](preset-manager.md) and [editor tests](../test/gm36_manage_presets_test.dart). Saves are per memory. A later failure can leave earlier saves committed. |
| L04 | Rename, credit, copy, duplicate, insert, empty and delete rows. [Undoable row edits](../test/gm36_manage_presets_test.dart) apply directly and preserve 128 slots. | [Metadata tests](../test/gm36_manage_metadata_test.dart) check precision, blank slots and author-only entries. |
| L05 | Open GM36 memories, text banks, single presets and original reports. Add protected catalogue references directly. | Partial. [Archive tests](../test/gm36_archive_test.dart), [file handling](documents.md) and [catalogue](gm36-catalog.md#preset-catalogue). Community files are optional. [Factory reads](../test/gm36_factory_test.dart) have synthetic coverage only. [Official import, edit and Share on Mac](verification.md#official-edit-and-share-export) tested for one bank. [First Store](verification.md#first-store-in-gm36remote) checked separately. No verified GM36 artist pack. |
| L06 | Export a named memory, text bank, saved preset, original SysEx or multiple libraries in a ZIP. | [Export formats](backup-fidelity.md#choose-an-export), [ZIP tests](../test/gm36_bundle_test.dart) and [browser downloads](../tool/test_web_instance.cjs). Platform share sheets need separate checks. |
| L07 | Reopen edits offline, compare complete banks and show AMP names only for unambiguous matches. | [AMP label tests](../test/gm36_amp_labels_test.dart) and [comparison tests](../test/gm36_comparison_test.dart) cover conflicts and native differences. |
| L08 | Convert Deluxe 40 libraries to GM36 copies after reviewing power positions. | [Manual conversion](gm36-libraries.md#deluxe-40-import), side-by-side wattages, cancellation and strict automatic opens have [test coverage](../test/gm40_memory_import_test.dart). [Text formats](gm36-libraries.md) can lack model identification. |

## Platform behavior

| ID | Acceptance | Coverage and limits |
| --- | --- | --- |
| D01 | Allow one running instance per desktop product. Forward incoming documents to the owner. Limit web ownership to the same site and storage partition. | [Desktop rules](desktop.md), [browser ownership](../tool/web_instance.test.cjs) and [platform results](verification.md). Windows runtime checks remain open. |
| D02 | Import a selected legacy catalog without modifying its files or replacing the active memory. | [Migration](../test/legacy_import_test.dart), [picker](../test/legacy_import_ui_test.dart) and [Windows profile](../test/windows_profile_test.dart) tests use synthetic records. |
| D03 | Deliver files at launch and while running. Finish accepted imports on a normal close. | [macOS delivery](../tool/macos_document_test.py) and [Linux queue](../tool/linux_open_test.sh) exercise local builds. Forced termination is outside this guarantee. |
| D04 | Keep the 1024 × 810 web editor top-aligned and centered when it fits. Allow scrolling and zoom in narrower windows. | [Scroll tests](../test/browser/desktop_scroll.dart) and [compiled editor](../tool/test_web_instance.cjs) include repeated resizing and wheel input. |
| D05 | Explain blocked startup, support offline editing without MIDI and ask for SysEx access on user intent. | [Access messages](../test/gm36_midi_access_ui_test.dart), [Web MIDI](../test/browser/web_midi.dart) and [browser recovery](midi.md#browser-messages) cover synthetic access and storage failures. Real browser MIDI remains open. |

## Earlier GM36 issue IDs

Use the detailed row IDs above for new issues. Earlier reports use these groups.

| Earlier group | Current rows |
| --- | --- |
| G01 faceplate, G06 help, G08 edit history and display | E01–E13, H08 |
| G02 libraries, G03 formats, G10 catalogue and labels | L01–L08 |
| G04 connection, G11 Live, G12 device controls | H01–H07, H14–H15, H17 |
| G05 backup and recovery | H09–H13, H16 |
| G07 desktop, G09 web and connection status | D01–D05, H01 |
