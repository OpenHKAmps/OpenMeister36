part of 'gm36_remote.dart';

String _slots(List<int> indexes) =>
    indexes.isEmpty ? 'None' : indexes.map((i) => i + 1).join(', ');

extension _DeviceDialogs on _RemoteState {
  /// Only changes to power or stored presets need a separate decision.
  /// Recall shares its confirmation with the slot's Preview action.
  Future<bool> _confirmChange({
    required String title,
    required String detail,
    required String action,
    Gm36Comparison? comparison,
  }) async {
    final midi = studio.midi;
    final route = midi.wmiHost == null
        ? '${midi.inputId} → ${midi.outputId}'
        : '${midi.wmiHost}:${midi.wmiPort}';
    return await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: Text(title),
            scrollable: true,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(detail),
                if (comparison != null)
                  TextButton(
                    onPressed: () => _showComparison(comparison),
                    child: const Text('Review individual changes'),
                  ),
                const SizedBox(height: 12),
                Text(route, style: Theme.of(dialog).textTheme.bodySmall),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: Text(action),
              ),
            ],
          ),
        ) ==
        true;
  }

  Future<void> _command(
    Gm36Operation operation,
    String label, {
    bool output = false,
    ({String title, String detail, String action})? confirmation,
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
      if (confirmation != null) {
        final confirmed = await _confirmChange(
          title: confirmation.title,
          detail: confirmation.detail,
          action: confirmation.action,
        );
        if (!mounted || !confirmed) return;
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
          (output && studio.comparing) ||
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
              (!output ||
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
                ? 'AMP readback matched $label.'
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
    final channel = amp.channel;
    final revision = amp.toneRevision;
    final bank = '${slot ~/ 4 + 1}${"ABCD"[slot % 4]}';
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
        scrollable: true,
        content: Text(
          canRecall
              ? 'Preview is local. Recall switches to $bank on MIDI channel $channel, ends Live edits and can discard unsaved changes.\n\n'
                    'Power and volume may change. Turn down Master and check that STORE is off and a suitable speaker cabinet is connected.'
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
            FilledButton(
              onPressed: () => Navigator.pop(dialog, 'recall'),
              child: Text('Recall ${slot + 1}'),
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
    if (!canRecall || channel != amp.channel || revision != amp.toneRevision) {
      throw StateError('AMP changed. Select a slot again.');
    }
    await _reviewOutput(slot: slot);
  }

  /// A program change can select a different output power. Both paths need
  /// fresh settings. The slot chooser already confirmed a recall.
  Future<void> _reviewOutput({int? slot, int? power}) async {
    if (_outputPending) return;
    final amp = studio.amp;
    final midi = studio.midi;
    final generation = amp.routeGeneration;
    final route = midi.routeRevision;
    final qualified = midi.verifiedModel;
    final hardware = studio.hardware;
    final channel = amp.channel;
    // A rehearsal can start with no settings. The first report establishes
    // its baseline. On a real route, reject any changes to the reviewed tone.
    final revision = amp.config == null ? null : amp.toneRevision;
    final soak = gm36ByCc[30]!;
    void check() {
      if (generation != amp.routeGeneration ||
          route != midi.routeRevision ||
          qualified != midi.verifiedModel ||
          hardware != studio.hardware ||
          channel != amp.channel ||
          (revision != null && revision != amp.toneRevision) ||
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
    if (_outputPending) return;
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
      if (slot != null) {
        await _command(operation, 'RECALL ${slot + 1}', output: true);
        return;
      }
      final level = off ? 'Speaker Off' : soak.display(power!);
      await _command(
        operation,
        'POWER',
        output: true,
        confirmation: (
          title: 'Set Power Soak to $level?',
          detail: off
              ? 'Speaker Off is independent of Global Mute. Check that STORE is off. Live edits will stop.'
              : 'Turn down Master and check that STORE is off and a suitable speaker cabinet is connected. Live edits will stop.',
          action: 'Set power',
        ),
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
      return;
    }

    if (soak) {
      await _command(
        amp.prepareSettings(globalSoak: enabled),
        'GLOBAL POWER',
        output: true,
        confirmation: (
          title: 'Turn Global Power Soak ${enabled ? "on" : "off"}?',
          detail:
              '${enabled ? "Keep the current power setting across presets." : "Each preset will use its saved power setting."} '
              'Turn down Master and check that STORE is off and a suitable speaker cabinet is connected.',
          action: enabled ? 'Turn on' : 'Turn off',
        ),
      );
      return;
    }
    await _command(amp.prepareSettings(globalEq: enabled), 'EQ');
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
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 24),
                    child: Text(
                      'Changing these settings can interrupt MIDI control.',
                    ),
                  ),
                  TextButton(
                    onPressed:
                        channel != config.midiChannel || omni != config.omni
                        ? () => Navigator.pop(dialog, SettingsReview.edits)
                        : null,
                    child: const Text('Apply changes'),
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
      final slots = plan.slots.length == 1 ? 'slot' : 'slots';
      final progressTitle = destination == null
          ? 'Restoring ${plan.slots.length} AMP $slots'
          : 'Storing AMP slot ${destination + 1}';
      final confirmed = await _confirmChange(
        title: destination == null
            ? 'Restore ${plan.slots.length} AMP $slots?'
            : 'Overwrite AMP slot ${destination + 1}?',
        detail:
            '$detail\n\nA verified backup is in Library. '
            '${plan.slots.length == 1 ? "This preset will be replaced." : "The listed presets will be replaced."} '
            '${plan.changesPower ? "Stored Power Soak settings differ." : "Power Soak settings stay unchanged."}',
        action: destination == null ? 'Restore' : 'Store',
        comparison: comparison,
      );
      if (!mounted || !confirmed) return;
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
              title: Text(progressTitle),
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
