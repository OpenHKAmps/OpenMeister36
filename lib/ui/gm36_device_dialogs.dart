part of 'gm36_remote.dart';

String _slots(List<int> indexes) =>
    indexes.isEmpty ? 'None' : indexes.map((i) => i + 1).join(', ');

extension _DeviceDialogs on _RemoteState {
  Future<bool> _approve(
    String phrase,
    String detail, {
    required bool power,
    Gm36Comparison? comparison,
    String? outputAcknowledgement,
  }) async {
    var input = '';
    var acknowledge = false;
    final midi = studio.midi;
    final route = midi.wmiHost == null
        ? '${midi.inputId} → ${midi.outputId}'
        : '${midi.wmiHost}:${midi.wmiPort}';
    return await showDialog<bool>(
          context: context,
          builder: (dialog) => StatefulBuilder(
            builder: (dialog, update) => AlertDialog(
              title: Text('Confirm $phrase'),
              scrollable: true,
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$route\n\n$detail\n\nGM36 beta. Check the model. Turn down Master, switch off Store and MIDI Learn, and leave other controllers idle.',
                  ),
                  if (comparison != null)
                    TextButton(
                      onPressed: () => _showComparison(comparison),
                      child: const Text('Review individual changes'),
                    ),
                  if (power)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        outputAcknowledgement ?? 'I authorize possible power and speaker output changes.',
                      ),

                      value: acknowledge,
                      onChanged: (v) => update(() => acknowledge = v == true),
                    ),
                  TextField(
                    decoration: InputDecoration(labelText: 'Type $phrase'),
                    onChanged: (v) => update(() => input = v),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialog),
                  child: const Text('Cancel'),
                ),
                TextButton(
                  onPressed: input == phrase && (!power || acknowledge)
                      ? () => Navigator.pop(dialog, true)
                      : null,
                  child: const Text('Send to AMP'),
                ),
              ],
            ),
          ),
        ) ??
        false;
  }

  Future<void> _command(
    Gm36Operation operation,
    String phrase,
    String description, {
    bool power = true,
    String? outputAcknowledgement,
  }) async {
    final generation = studio.amp.routeGeneration;
    final midi = studio.midi;
    final wasLive = studio.amp.live;
    final qualified = midi.verifiedModel;
    final route = midi.routeRevision;
    final hardware = studio.hardware;
    // Planning a write revokes Live and its undo point. Freeze the operation
    // and route before review, but leave both intact if the user cancels.
    if (!operation.current || studio.storeBlocked) {
      throw StateError('GM36 changed. Review the operation again.');
    }
    if (!operation.isMute) {
      if (!await _approve(
            phrase,
            description,
            power: power,
            outputAcknowledgement: outputAcknowledgement,
          ) ||
          !mounted) {
        return;
      }
      if (studio.amp.pendingHeartbeat != null) {
        await studio.waitForHeartbeat();
        if (!mounted) return;
      }
      if (qualified != midi.verifiedModel ||
          route != midi.routeRevision ||
          generation != studio.amp.routeGeneration ||
          hardware != studio.hardware ||
          studio.storing ||
          (outputAcknowledgement != null && studio.comparing) ||
          studio.storeBlocked ||
          studio.amp.busy ||
          !studio.amp.panelCurrent) {
        throw StateError('AMP changed. Review the operation again.');
      }
    }
    if (!operation.current) {
      throw StateError('GM36 changed. Review the operation again.');
    }
    final plan = midi.prepareWrite([operation.message]);
    try {
      if (!mounted) return;
      final permit = plan.authorize();
      try {
        await operation.execute(
          permit.send,
          isCurrent: () =>
              mounted &&
              permit.active &&
              (outputAcknowledgement == null ||
                  (qualified == midi.verifiedModel &&
                      route == midi.routeRevision &&
                      generation == studio.amp.routeGeneration)),
        );
        if (!mounted ||
            !permit.active ||
            !midi.connected ||
            midi.routeRevision != plan.routeRevision ||
            studio.amp.routeGeneration != generation) {
          throw StateError(
            'Connection changed. Check the AMP before continuing.',
          );
        }
        // The mute lamp already shows the verified result. A change to
        // Live still needs a separate explanation.
        if (operation.isMute) {
          if (wasLive) _notice('Live edits are now off.');
        } else {
          _notice(
            operation.hasReadback
                ? 'AMP readback matched $phrase.'
                : 'Pedal command sent. No position readback is available.',
          );
        }
      } finally {
        permit.close();
      }
    } finally {
      plan.cancel();
    }
  }

  Future<void> _selectPhysical(int slot) async {
    if (_outputPending) return;
    final amp = studio.amp;
    final midi = studio.midi;
    final qualified = midi.verifiedModel;
    final route = midi.routeRevision;
    final canRecall =
        midi.allowsRecall &&
        amp.panelCurrent &&
        !studio.storeBlocked &&
        !amp.foregroundBusy &&
        !studio.comparing &&
        !studio.storing;
    final generation = amp.routeGeneration;
    final action = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('AMP slot ${slot + 1}'),
        content: Text(
          canRecall
              ? 'Preview reads the stored tone locally. Recall changes the sounding preset on your amplifier.'
              : 'Preview only. The sounding preset will stay unchanged. Recall needs a current amp tone, a verified connection, a connected speaker cabinet and Store off.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, 'preview'),
            child: const Text('Preview'),
          ),
          if (canRecall)
            TextButton(
              onPressed: () => Navigator.pop(dialog, 'recall'),
              child: const Text('Review recall'),
            ),
        ],
      ),
    );
    if (!mounted || action == null) return;
    void checkRoute() {
      if (generation != amp.routeGeneration ||
          !studio.hardware ||
          studio.storing ||
          route != midi.routeRevision ||
          qualified != midi.verifiedModel) {
        throw StateError('AMP connection changed. Select a slot again.');
      }
    }

    checkRoute();
    if (action == 'preview') {
      if (!amp.bank.containsKey(slot)) await amp.requestBank();
      if (amp.error != null) throw StateError(amp.error!);
      if (!mounted) return;
      checkRoute();
      studio.select(slot);
      return;
    }
    await _reviewOutput(slot: slot);
  }

  /// A program change can select a different output power. Both paths need
  /// fresh settings, the existing panel and a separate, explicit review.
  Future<void> _reviewOutput({int? slot, int? power}) async {
    if (_outputPending) return;
    final amp = studio.amp;
    final midi = studio.midi;
    final generation = amp.routeGeneration;
    final route = midi.routeRevision;
    final qualified = midi.verifiedModel;
    final hardware = studio.hardware;
    final soak = gm36ByCc[30]!;
    void check() {
      if (generation != amp.routeGeneration ||
          route != midi.routeRevision ||
          qualified != midi.verifiedModel ||
          hardware != studio.hardware ||
          !amp.panelCurrent ||
          studio.storing ||
          studio.comparing ||
          studio.storeBlocked ||
          amp.busy) {
        throw StateError(
          'Read the current AMP tone and turn off Store and Compare first.',
        );
      }
    }

    if (studio.amp.pendingHeartbeat != null) {
      await studio.waitForHeartbeat();
      if (!mounted) return;
    }
    if (!qualified && !midi.allowsSpeakerOff && !midi.allowsRecall) {
      _notice(_ampControlStatus);
      return;
    }
    check();
    _outputPending = true;
    try {
      if (power == null && slot == null) {
        if (!midi.allowsSpeakerOff && !midi.allowsPower) {
          _notice('Read full AMP settings before selecting Power Soak.');
          return;
        }
        power = await showDialog<int>(
          context: context,
          builder: (dialog) => SimpleDialog(
            title: const Text('Power Soak'),
            children: [
              for (final (index, label) in soak.choices.indexed)
                if (index == 0 ? midi.allowsSpeakerOff : midi.allowsPower)
                  SimpleDialogOption(
                    onPressed: () => Navigator.pop(dialog, soak.rawFor(index)),
                    child: Text(index == 0 ? 'Speaker Off' : label),
                  ),
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('Cancel'),
              ),
            ],
          ),
        );
        if (power == null || !mounted) return;
        if (studio.amp.pendingHeartbeat != null) {
          await studio.waitForHeartbeat();
          if (!mounted) return;
        }
        check();
      }
      await amp.requestConfig();
      if (!mounted) return;
      check();
      final config = amp.config;
      if (amp.error != null || config == null) {
        throw StateError(amp.error ?? 'Read full AMP settings first.');
      }
      if (qualified &&
          config.omni != true &&
          config.midiChannel != amp.channel) {
        throw StateError(
          'Match the APP MIDI channel to the amp before continuing.',
        );
      }
      final off = power == 0;
      final allowed = slot != null
          ? midi.allowsRecall
          : off
          ? midi.allowsSpeakerOff
          : midi.allowsPower;
      if (!allowed || (!off && !config.speakerConnected)) {
        throw StateError(
          'Output change blocked. Check the amp and speaker connection, then recheck the speaker jack.',
        );
      }
      final operation = slot != null
          ? amp.prepareRecall(slot)
          : amp.prepareSoak(power!);
      final target = slot != null
          ? 'Recall slot ${slot + 1} (bank ${slot ~/ 4 + 1}${"ABCD"[slot % 4]}) on MIDI channel ${amp.channel}. An armed amp could overwrite this preset. The preset may change speaker output and volume.'
          : 'Set Power Soak to ${off ? "Speaker Off" : soak.display(power!)}. This is independent of Global Mute.';
      await _command(
        operation,
        slot != null ? 'RECALL ${slot + 1}' : 'POWER',
        '$target Unsaved AMP edits may be lost. Live edits will stop.',
        outputAcknowledgement: off
            ? 'The physical STORE light is off. Switch the speaker output off.'
            : 'The physical STORE light is off and a suitable speaker cabinet is connected to the amp. I authorize possible output power changes.',
      );
    } finally {
      _outputPending = false;
    }
  }

  Future<void> _reviewGlobal({required bool enabled, bool soak = false}) async {
    final amp = studio.amp;
    final generation = amp.routeGeneration;
    if (studio.amp.pendingHeartbeat != null) {
      await studio.waitForHeartbeat();
      if (!mounted) return;
    }
    await amp.requestConfig();
    if (!mounted || generation != amp.routeGeneration) return;
    final config = amp.config;
    if (amp.error != null || config == null || !studio.midi.allowsSetup) {
      throw StateError('Check the amp connection and read settings again.');
    }
    if (soak &&
        (studio.midi.verifiedIdentity?.supportsGlobalSoak != true ||
            !studio.midi.allowsPower)) {
      throw StateError('Check GM36 firmware and the speaker connection.');
    }
    if ((soak ? config.globalSoak : config.globalEq) == enabled) {
      _notice('The amp already reports this setting.');
      return;
    }
    if (soak) {
      await _command(
        amp.prepareSettings(globalSoak: enabled),
        'GLOBAL POWER',
        enabled
            ? 'Keep the current Power Soak across presets. Firmware support is unverified on a physical GM36.'
            : 'Use each preset’s saved Power Soak. Output power or volume may change immediately.',
        outputAcknowledgement: 'The physical STORE light is off and a suitable speaker cabinet is connected. I authorize possible output power changes.',
      );
      return;
    }
    await _command(
      amp.prepareSettings(globalEq: enabled),
      'EQ',
      enabled
          ? 'Share Resonance and Presence across presets.'
          : 'Use the Resonance and Presence stored in each preset.',
      power: false,
    );
  }

  Future<void> _configureAmp() async {
    final amp = studio.amp;
    final midi = studio.midi;
    final generation = amp.routeGeneration;
    final route = midi.routeRevision;
    final qualified = midi.verifiedModel;
    void checkRoute() {
      if (generation != amp.routeGeneration ||
          route != midi.routeRevision ||
          qualified != midi.verifiedModel ||
          !midi.allowsSetup) {
        throw StateError('AMP connection changed. Read settings again.');
      }
    }

    if (studio.amp.pendingHeartbeat != null) {
      await studio.waitForHeartbeat();
      if (!mounted) return;
    }
    await amp.requestConfig();
    if (!mounted) return;
    checkRoute();
    final config = amp.config;
    if (amp.error != null || config == null) {
      throw StateError(amp.error ?? 'A full AMP settings report is required.');
    }
    var channel = config.midiChannel;
    var omni = config.omni;
    var defaults = false;
    final review = await showDialog<SettingsReview>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, update) => defaults
            ? AmpDefaults(
                channel: config.midiChannel,
                omni: config.omni,
                globalEq: config.globalEq,
                globalSoak: midi.verifiedIdentity?.supportsGlobalSoak == true
                    ? config.globalSoak
                    : null,
                canChangeSoak: midi.allowsPower,
                onBack: () => update(() => defaults = false),
              )
            : SimpleDialog(
                title: const Text('Amplifier settings'),
                children: [
                  ListTile(
                    title: const SettingLabel(
                      'MIDI channel',
                      SettingHelp.ampChannel,
                    ),
                    trailing: DropdownButton<int>(
                      value: channel,
                      items: [
                        for (var i = 1; i <= 16; i++)
                          DropdownMenuItem(value: i, child: Text('$i')),
                      ],
                      onChanged: (v) => update(() => channel = v!),
                    ),
                  ),
                  SwitchListTile(
                    title: const SettingLabel('Omni mode', SettingHelp.ampOmni),
                    value: omni,
                    onChanged: (v) => update(() => omni = v),
                  ),
                  TextButton(
                    onPressed:
                        channel != config.midiChannel || omni != config.omni
                        ? () => Navigator.pop(dialog, SettingsReview.edits)
                        : null,
                    child: const Text('Review changes'),
                  ),
                  TextButton(
                    onPressed: () => update(() => defaults = true),
                    child: const Text('Review amp defaults'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(dialog),
                    child: const Text('Cancel'),
                  ),
                ],
              ),
      ),
    );
    if (!mounted || review == null) return;
    if (studio.amp.pendingHeartbeat != null) {
      await studio.waitForHeartbeat();
      if (!mounted) return;
    }
    checkRoute();
    // Reachability polls replace the report object even when all four
    // bytes, including the speaker jack and other status bits, are unchanged.
    if (!listEquals(amp.config?.bytes, config.bytes)) {
      throw StateError('Settings changed. Read again.');
    }
    if (review == SettingsReview.defaultEq ||
        review == SettingsReview.defaultSoak) {
      return _reviewGlobal(
        soak: review == SettingsReview.defaultSoak,
        enabled: false,
      );
    }
    if (review == SettingsReview.defaultRouting) {
      channel = 1;
      omni = true;
    }
    await _command(
      amp.prepareSettings(midiChannel: channel, omni: omni),
      'SETTINGS',
      'Set AMP channel $channel and turn Omni ${omni ? "on" : "off"}. Global EQ stays unchanged. This can interrupt MIDI control.',
      power: false,
    );
  }

  Future<void> _showComparison(Gm36Comparison comparison) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => Gm36ComparisonScreen(report: comparison),
    ),
  );

  /// A mixed bank must not turn into an implicit partial transfer. Leave
  /// every slot intact and let the user inspect the exact proposed changes.
  Future<void> _blockedTransfer(
    Gm36Comparison comparison,
    TransferPlan plan,
  ) async {
    final affected = [
      for (final row in comparison.changes)
        if (row.fields.any((f) => f.label == gm36ByCc[30]!.label)) row.slot,
    ];
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: Text(
          plan.changesPower ? 'Power Soak mismatch' : 'Reserved data mismatch',
        ),
        content: Text(
          [
            'Nothing was written to AMP. A protected backup is in Library.',
            if (plan.changesPower)
              'Power Soak must match the AMP destination. Check slot${affected.length == 1 ? "" : "s"} ${_slots(affected)}. Edit and store matching values in APP before trying again.',
            if (plan.changesOpaque) 'Reserved data differs. Use a backup with matching reserved data or store individual APP presets.',
          ].join('\n\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => _showComparison(comparison),
            child: const Text('Compare changes'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _review({int? destination, bool compareOnly = false}) async {
    if (!compareOnly && (!studio.midi.allowsStore || studio.storeBlocked)) {
      _notice(
        'Read the current GM36 tone and settings on one wired interface with Store and MIDI Learn off. Hold Compare to compare the bank.',
      );
      return;
    }
    final host = Navigator.of(context, rootNavigator: true);
    final preparing = showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: Text(compareOnly ? 'Reading AMP' : 'Verifying AMP backup'),
          content: const LinearProgressIndicator(),
        ),
      ),
    );
    final BankReview review;
    try {
      review = await studio.reviewBank(
        destination: destination,
        compareOnly: compareOnly,
      );
    } finally {
      if (host.mounted) host.pop();
      await preparing;
    }
    final plan = review.plan;
    try {
      if (!mounted) return;
      final detail =
          '${review.label}\n${plan.slots.length} of 128 slots differ\n${_slots(plan.slots)}';
      final comparison = Gm36Comparison(
        before: 'GM36 bank',
        after: review.label,
        target: studio.catalog.library,
        sourceDump: plan.before,
        targetDump: plan.target,
      );
      if (compareOnly || plan.slots.isEmpty) {
        await _showComparison(comparison);
        return;
      }
      if ((plan.changesPower || plan.changesOpaque) &&
          !studio.midi.allowsPowerTransfer) {
        await _blockedTransfer(comparison, plan);
        return;
      }
      final phrase = destination == null
          ? 'RESTORE ${plan.slots.length}'
          : 'STORE ${destination + 1}';
      if (!await _approve(
            phrase,
            '$detail\n\nTwo matching bank reads saved to Library. The listed slots will be overwritten. ${plan.changesPower ? "Stored Power Soak settings differ." : "Stored Power Soak settings stay unchanged."}',
            power: studio.midi.allowsPowerTransfer,
            comparison: comparison,
          ) ||
          !mounted) {
        return;
      }
      final progress = ValueNotifier<TransferProgress?>(null);
      final navigator = Navigator.of(context, rootNavigator: true);
      final popup = showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialog) => PopScope(
          canPop: false,
          child: ValueListenableBuilder(
            valueListenable: progress,
            builder: (context, p, _) => AlertDialog(
              title: Text(phrase),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${p?.phase.name ?? "Starting"} • ${p?.verified.length ?? 0} of ${plan.slots.length} verified',
                  ),
                  LinearProgressIndicator(
                    value: (p?.verified.length ?? 0) / plan.slots.length,
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: studio.cancelTransfer,
                  child: const Text('Stop transfer'),
                ),
              ],
            ),
          ),
        ),
      );
      try {
        await review.commit((p) => progress.value = p);
        _notice(
          review.journalError == null
              ? 'All 128 slots match. Read the current tone before editing.'
              : 'All 128 slots match. Transfer history could not be updated. Do not repeat the transfer.',
        );
      } finally {
        if (navigator.mounted) navigator.pop();
        await popup;
        progress.dispose();
      }
    } finally {
      review.cancel();
    }
  }

  Future<void> _store(int slot) async {
    if (studio.hardware && !studio.amp.simulated) {
      return _review(destination: slot);
    }
    await studio.store(slot);
    _notice('Preset stored.');
  }
}
