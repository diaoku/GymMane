part of 'session_screen.dart';

/// The set the person tapped, and whether it was done then. It counts until it is ticked or unticked, by whatever
/// way: the button, the voice, a clock or the watch. Without it the next set to do is shown.
final _pickedSet = ValueNotifier<({SessionSet set, bool done})?>(null);

void _pick(SessionSet? st) => _pickedSet.value = st == null ? null : (set: st, done: st.done);

/// The tapped set while it still counts. A locked page only offers what is next.
SessionSet? get _picked {
  final p = _pickedSet.value;
  if (p == null || p.set.done != p.done) return null;
  return fit.sessionLocked && fit.session?.manual != true ? null : p.set;
}

bool get _persian => appLanguage == 'fa';

/// A number as the page shows it.
String _n(Object v) => _persian ? faDigits('$v'.replaceAll('.', '٫')) : '$v';

typedef _Field = ({
  String label,
  String value,
  VoidCallback less,
  VoidCallback more,
  void Function(BuildContext) edit,
});

/// The live page with a server: one exercise, its sets in a table, the current set in big numbers, one button.
/// Everything else the original page offers is under the three dots or further down.
extension _LivePage on SessionScreen {
  Widget _live(BuildContext context, GymColors gc) => ValueListenableBuilder<({SessionSet set, bool done})?>(
        valueListenable: _pickedSet,
        builder: (context, _, _) => _livePage(context, gc, _picked),
      );

  Widget _livePage(BuildContext context, GymColors gc, SessionSet? picked) {
    final s = fit.session!;
    final ex = fit.currentExercise;
    final i = s.currentIndex;
    final locked = fit.sessionLocked && !s.manual;
    final j = ex == null ? -1 : _shownSet(ex, picked);
    final resting = s.restRemaining != null;
    final holding = fit.holding && fit.holdEx >= 0;
    return SafeArea(
      child: Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 0), child: _liveTop(context, gc, s, locked)),
        Expanded(
          child: _ExerciseStage(
            index: i,
            haptic: true,
            autoMoves: fit.autoMoves,
            child: SizedBox.expand(
              child: ScrollFade(
                child: SingleChildScrollView(
                key: ValueKey('live-$i'),
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 20),
                child: ex == null
                    ? _guard(locked, _addButtons(context, i, null))
                    : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        LookTitle(
                          sessionExerciseName(s, ex),
                          size: 30,
                          live: true,
                          subtitle: _setLine(ex, j),
                          ring: _guard(
                            locked,
                            RoundAction(
                              size: 46,
                              label: t.moreOptions,
                              onTap: () => _listExerciseMenu(context, i, session: _sessionActions(context, s)),
                              child: Icon(PhosphorIconsBold.dotsThree, size: 24, color: gc.pillText),
                            ),
                          ),
                        ),
                        if (s.deload) ...[const SizedBox(height: 12), _guard(locked, _deloadNote(gc))],
                        const SizedBox(height: 14),
                        _tables(context, gc, s, ex, i, j, locked),
                        const SizedBox(height: 12),
                        if (j >= 0) _guard(locked, _numbers(context, gc, ex, i, j)),
                        const SizedBox(height: 12),
                        _guard(locked, _addButtons(context, i, ex)),
                        _clockCard(ex),
                        _guard(locked, _about(context, gc, ex)),
                      ]),
              ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (holding) ...[
              KeyedSubtree(key: const ValueKey('hold'), child: _ticking(() => _holdDock(gc))),
              const SizedBox(height: 10),
            ] else if (resting) ...[
              KeyedSubtree(key: const ValueKey('rest'), child: _restDock(context, gc, s)),
              const SizedBox(height: 10),
            ],
            _liveButton(gc, s, ex, i, j, locked, picked),
            _guard(locked, _nextLine(gc, s, i)),
          ]),
        ),
      ]),
    );
  }

  // ---------- which set ----------

  int _shownSet(SessionExercise ex, SessionSet? picked) {
    if (ex.sets.isEmpty) return -1;
    final own = picked == null ? -1 : ex.sets.indexWhere((x) => identical(x, picked));
    if (own >= 0) return own;
    final open = ex.sets.indexWhere((x) => !x.done);
    return open >= 0 ? open : ex.sets.length - 1;
  }

  static bool _numbered(SessionSet x) => x.kind != SetKind.warmup && x.kind != SetKind.drop;

  /// One count for the table, the line under the name and the button: warm-ups and drops go by their kind.
  static int _number(SessionExercise ex, int j) => ex.sets.take(j + 1).where(_numbered).length;
  static int _numbers1(SessionExercise ex) => ex.sets.where(_numbered).length;

  /// «ست ۳», or the kind of a set without a number.
  static String _setName(SessionExercise ex, int j) => _numbered(ex.sets[j])
      ? (_persian ? 'ست ${_n(_number(ex, j))}' : '${t.setsCaps.toLowerCase()} ${_number(ex, j)}')
      : setKindLabel(ex.sets[j].kind);

  static String _setLine(SessionExercise ex, int j) {
    if (j < 0) return '';
    final st = ex.sets[j];
    final total = _numbers1(ex);
    if (_persian && !ex.hasUndone && st.done) return 'همه‌ی ست‌ها انجام شد';
    if (!_numbered(st)) return setKindLabel(st.kind);
    return _persian ? 'ست ${_n(_number(ex, j))} از ${_n(total)}' : '${_setName(ex, j)} / $total';
  }

  // ---------- the top ----------

  Widget _liveTop(BuildContext context, GymColors gc, WorkoutSession s, bool locked) {
    final step = fit.sessionProgressLabel;
    if (locked) {
      return Row(children: [
        Expanded(child: Align(alignment: AlignmentDirectional.centerStart, child: _lockedChip(gc))),
        _liveBpm(gc),
        _ticking(() => Text(_n(fit.elapsedLabel),
            textDirection: TextDirection.ltr,
            style: AppTheme.f(16, weight: FontWeight.w400, color: gc.textSecondary))),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _ticking(() => LiveTopRow(
            step: _n(step),
            onStep: () => showSessionOverview(context),
            stepHint: t.workoutOverview,
            clock: s.manual ? '' : _n(fit.elapsedLabel),
            beside: s.manual ? null : _liveBpm(gc),
            endLabel: _persian ? 'پایان' : sentenceCase(t.finishSession),
            onEnd: fit.finishSession,
          )),
      if (s.manual) Padding(padding: const EdgeInsets.only(top: 6, bottom: 6), child: _manualBar(context, gc, s)),
      if (fit.sessionPaused)
        Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 6),
          child: LookNotice(t.paused,
              icon: PhosphorIconsFill.pause, action: t.resumeWorkout, onAction: fit.toggleSessionPause),
        ),
    ]);
  }

  /// What concerns the whole workout, first in the menu of the three dots.
  List<OptionItem> _sessionActions(BuildContext context, WorkoutSession s) {
    final volume = fit.sessionVolumeKg;
    return [
      if (!s.manual) ...[
        OptionItem(fit.sessionPaused ? t.resumeWorkout : t.pauseWorkout,
            icon: fit.sessionPaused ? PhosphorIconsRegular.play : PhosphorIconsRegular.pause,
            onTap: fit.toggleSessionPause),
        OptionItem(t.lockWorkout, icon: PhosphorIconsRegular.fingerprint, onTap: () => _setLock(true)),
      ],
      OptionItem(t.stepOutOfWorkout, icon: PhosphorIconsRegular.signOut, onTap: fit.stepOutOfSession),
      OptionItem(t.workoutOverview,
          icon: PhosphorIconsRegular.listBullets,
          detail: volume > 0 ? '${sentenceCase(t.volume)}: ${_n(fit.weightValue(volume))} ${_unit(fit.units)}' : null,
          onTap: () => showSessionOverview(context)),
      OptionItem(t.sessionMuscles,
          icon: PhosphorIconsRegular.personArmsSpread, onTap: () => showSessionMusclesSheet(context)),
      if (fit.raceDelta case final delta?)
        OptionItem(t.raceTitle,
            icon: PhosphorIconsRegular.flagCheckered,
            trailing: RaceChip(delta: delta),
            onTap: () => showRaceSheet(context)),
    ];
  }

  static String _unit(String unit) => !_persian
      ? unit
      : switch (unit) { 'kg' => 'کیلو', 'lb' => 'پوند', 'km' => 'کیلومتر', 'mi' => 'مایل', _ => unit };

  // ---------- the sets ----------

  /// The table of the open exercise; in a superset with its partners, tied by the bracket.
  Widget _tables(BuildContext context, GymColors gc, WorkoutSession s, SessionExercise ex, int i, int j, bool locked) {
    final table = _table(context, gc, ex, i, j, locked);
    final chain = fit.chainAt(i);
    if (chain.length < 2) return table;
    final rounds = _numbers1(ex);
    final round = ex.sets.where((x) => x.done && _numbered(x)).length + 1;
    return SupersetGroup(
      label: fit.inJumpSet ? t.jumpSet : t.superset,
      detail: _persian && rounds > 0 ? 'دور ${_n(round > rounds ? rounds : round)} از ${_n(rounds)}' : null,
      active: chain.indexOf(i),
      children: [
        for (final (n, k) in chain.indexed)
          if (k == i)
            table
          else
            _guard(
              locked,
              LookGroup([
                PlanRow(
                  number: _n(n + 1),
                  title: sessionExerciseName(s, s.exercises[k]),
                  values: _summary(s.exercises[k]),
                  onTap: () => fit.goToExercise(k),
                ),
              ]),
            ),
      ],
    );
  }

  Widget _table(BuildContext context, GymColors gc, SessionExercise ex, int i, int j, bool locked) {
    final mode = fit.modeOf(ex.id);
    final repsOnly = fit.isRepsOnly(ex.id);
    final weight = _persian ? 'وزنه (${_unit(fit.unitsFor(ex.id))})' : t.weightCol(fit.unitsFor(ex.id));
    return SoftCard(
      padding: const EdgeInsets.all(12),
      child: SetTable(
        setHead: _persian ? 'ست' : t.setCol,
        weightHead: mode == 'cardio'
            ? (_persian ? 'مسافت (${_unit(fit.distanceUnitFor(ex.id))})' : t.distanceCol(fit.distanceUnitFor(ex.id)))
            : repsOnly
                ? (_persian ? 'وزنه' : t.weightLabel)
                : weight,
        repsHead: mode.isNotEmpty ? (_persian ? 'زمان' : t.timeCol) : sentenceCase(t.repsCol),
        doneLabel: _persian ? 'انجام شد' : t.done,
        sets: [
          for (final (k, st) in ex.sets.indexed)
            SetEntry(
              number: _numbered(st) ? _n(_number(ex, k)) : '',
              kind: st.kind,
              weight: _load(ex, st, mode, repsOnly),
              reps: _effort(ex, st, mode),
              done: st.done,
              current: k == j,
              trailing: _tick(gc, i, k, st),
              onTap: locked
                  ? null
                  : () {
                      HapticFeedback.selectionClick();
                      _pick(st);
                    },
              onLongPress: locked
                  ? null
                  : () {
                      HapticFeedback.mediumImpact();
                      _kindSheet(context, i, k, st.kind);
                    },
              onEnd: locked || !st.done ? null : () => _untick(i, k, st),
              wrap: (row) => _swipeSet(context, gc, i, k, st, locked, row),
            ),
        ],
      ),
    );
  }

  void _untick(int i, int k, SessionSet st) {
    HapticFeedback.selectionClick();
    fit.toggleSet(i, k);
    _pick(st);
  }

  Widget? _tick(GymColors gc, int i, int k, SessionSet st) {
    final record = fit.liveSetIsRecord(i, k);
    if (!st.done && !st.half && st.note.trim().isEmpty && st.rpe == null) return null;
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (record)
          Icon(PhosphorIconsFill.trophy, size: 17, color: gc.brass, semanticLabel: t.personalRecord)
        else if (st.note.trim().isNotEmpty)
          Icon(PhosphorIconsFill.notePencil, size: 14, color: gc.accent),
        if (st.done)
          Icon(PhosphorIconsBold.check, size: 22, color: gc.sage, textDirection: TextDirection.ltr)
        else if (st.half)
          Icon(PhosphorIconsFill.circleHalf, size: 20, color: gc.sage),
      ]),
    );
  }

  static String _load(SessionExercise ex, SessionSet st, String mode, bool repsOnly) {
    if (mode == 'cardio') return _n(fit.distanceValueFor(ex.id, st.km ?? 0));
    if (repsOnly) return _persian ? 'وزن بدن' : '—';
    return _n(fit.weightValueFor(ex.id, st.weight));
  }

  static String _effort(SessionExercise ex, SessionSet st, String mode) => mode.isNotEmpty
      ? _n(durationLabel(st.sec ?? 0))
      : st.repsR != null
          ? _n('${st.reps} / ${st.repsR}')
          : _n(st.reps);

  /// Sets, reps and weight of an exercise in three columns, from its next set.
  static List<LookStat> _summary(SessionExercise ex) {
    final mode = fit.modeOf(ex.id);
    final repsOnly = fit.isRepsOnly(ex.id);
    final main = ex.sets.where(_numbered);
    final next = main.where((x) => !x.done).firstOrNull ?? main.lastOrNull ?? ex.sets.firstOrNull;
    if (next == null) return const [];
    final cardio = mode == 'cardio';
    return [
      LookStat(_n(main.isEmpty ? ex.sets.length : main.length), _persian ? 'ست' : t.setsCaps.toLowerCase()),
      LookStat(_effort(ex, next, mode), mode.isNotEmpty ? '' : t.repsCol.toLowerCase()),
      if (cardio)
        LookStat(_load(ex, next, mode, false), _unit(fit.distanceUnitFor(ex.id)))
      else if (repsOnly || next.weight <= 0)
        LookStat('', _persian ? 'وزن بدن' : '')
      else
        LookStat(_load(ex, next, mode, false), _unit(fit.unitsFor(ex.id))),
    ];
  }

  // ---------- the big numbers ----------

  Widget _numbers(BuildContext context, GymColors gc, SessionExercise ex, int i, int j) {
    final mode = fit.modeOf(ex.id);
    final fields = _fields(ex, i, j, mode, fit.isRepsOnly(ex.id));
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (n, f) in fields.indexed) ...[
          if (n > 0) const SizedBox(height: 10),
          NumberStepper(
            label: f.label,
            value: f.value,
            minusLabel: '${t.decrease}: ${f.label}',
            plusLabel: '${t.increase}: ${f.label}',
            onMinus: f.less,
            onPlus: f.more,
            onEdit: () => f.edit(context),
          ),
        ],
        if (_showsEffort(mode)) ..._effortRow(context, gc, ex, i, j, mode),
      ]),
    );
  }

  /// How hard it was. Asks for the set just done, or shows the one that is picked.
  List<Widget> _effortRow(BuildContext context, GymColors gc, SessionExercise ex, int i, int j, String mode) {
    final last = ex.sets.lastIndexWhere((x) => x.done);
    final k = !ex.sets[j].done && last >= 0 && _asksEffort(ex, last, mode) ? last : j;
    final rpe = ex.sets[k].rpe;
    final scale = fit.usesRir ? 'RIR' : 'RPE';
    return [
      const SizedBox(height: 12),
      SizedBox(height: 1, child: ColoredBox(color: gc.hairline)),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: Text(_persian ? 'سختی ${_setName(ex, k)} ($scale)' : '$scale · ${_setName(ex, k)}',
              style: AppTheme.f(15, weight: FontWeight.w400, color: gc.text, height: 1.4)),
        ),
        ActionPill(rpe == null ? '—' : _n(fmt(fit.usesRir ? 10 - rpe : rpe)),
            semanticLabel: scale, onTap: () => _editEffort(context, i, k, rpe)),
      ]),
    ];
  }

  List<_Field> _fields(SessionExercise ex, int i, int j, String mode, bool repsOnly) {
    final st = ex.sets[j];
    final id = ex.id;
    final cardio = mode == 'cardio';
    _Field reps(String label, String title, int value, void Function(int) bump, void Function(int) save) => (
          label: label,
          value: _n(value),
          less: () => bump(-1),
          more: () => bump(1),
          edit: (context) => _ruler(context,
              title: title,
              value: value.toDouble(),
              max: 100,
              step: 1,
              majorEvery: 5,
              typeFirst: true,
              onSave: (v) => save(v.round())),
        );
    final _Field weight = (
      label: _unit(fit.unitsFor(id)),
      value: _n(fit.weightValueFor(id, st.weight)),
      less: () => fit.bumpSessionWeight(i, j, -1),
      more: () => fit.bumpSessionWeight(i, j, 1),
      edit: (context) => _ruler(context,
          title: t.weightTitle(fit.unitsFor(id).toUpperCase()),
          value: fit.toShownFor(id, st.weight),
          max: fit.isLbFor(id) ? 1540 : 700,
          step: fit.rulerStepFor(id),
          majorEvery: 10,
          unit: fit.unitsFor(id),
          typedDecimals: true,
          typeFirst: true,
          units: [
            RulerUnit('kg', max: 700, step: fit.rulerStepIn(false), toBase: (v) => v, fromBase: (v) => v),
            RulerUnit('lb', max: 1540, step: fit.rulerStepIn(true), toBase: fit.lbToKg, fromBase: fit.kgToLb),
          ],
          onUnit: (u) => fit.setExerciseUnits(id, u),
          onSave: (v) => fit.setSessionWeightShown(i, j, v)),
    );
    final _Field time = (
      label: _persian ? 'زمان' : t.timeCol,
      value: _n(durationLabel(st.sec ?? 0)),
      less: () => fit.bumpSessionSeconds(i, j, cardio ? -60 : -15),
      more: () => fit.bumpSessionSeconds(i, j, cardio ? 60 : 15),
      edit: (context) => cardio
          ? _ruler(context,
              title: t.timeMinutesTitle,
              value: ((st.sec ?? 0) / 60).roundToDouble(),
              max: 300,
              step: 1,
              majorEvery: 5,
              unit: 'min',
              onSave: (v) => fit.setSessionSeconds(i, j, (v * 60).round()))
          : _ruler(context,
              title: t.timeSecondsTitle,
              value: (st.sec ?? 0).toDouble(),
              max: 3600,
              step: 5,
              majorEvery: 6,
              format: (v) => clockLabel(v.round()),
              onSave: (v) => fit.setSessionSeconds(i, j, v.round())),
    );
    if (cardio) {
      return [
        (
          label: _unit(fit.distanceUnitFor(id)),
          value: _n(fit.distanceValueFor(id, st.km ?? 0)),
          less: () => fit.bumpSessionDistance(i, j, -1),
          more: () => fit.bumpSessionDistance(i, j, 1),
          edit: (context) => _ruler(context,
              title: t.distanceTitle(fit.distanceUnitFor(id)),
              value: fit.toDisplayKmFor(id, st.km ?? 0),
              max: 100,
              step: 0.1,
              majorEvery: 10,
              unit: fit.distanceUnitFor(id),
              onSave: (v) => fit.setSessionDistanceShown(i, j, v)),
        ),
        time,
      ];
    }
    if (mode == 'time') return [if (!repsOnly) weight, time];
    if (fit.sidedRepsIn(ex)) {
      return [
        if (!repsOnly) weight,
        reps(t.repsLeftTitle, t.repsLeftTitle, st.reps, (d) => fit.bumpSessionReps(i, j, d),
            (v) => fit.setSessionReps(i, j, v)),
        reps(t.repsRightTitle, t.repsRightTitle, st.repsR ?? st.reps, (d) => fit.bumpSessionRepsRight(i, j, d),
            (v) => fit.setSessionRepsRight(i, j, v)),
      ];
    }
    final goal = st.goal;
    final word = _persian ? 'تکرار' : t.repsCol.toLowerCase();
    return [
      if (!repsOnly) weight,
      reps(
          goal == null || st.done
              ? word
              : _persian
                  ? '$word، هدف ${_n(goal.replaceAll('-', ' تا ').replaceAll('–', ' تا '))}'
                  : '$word · $goal',
          t.repsTitle,
          st.reps,
          (d) => fit.bumpSessionReps(i, j, d),
          (v) => fit.setSessionReps(i, j, v)),
    ];
  }

  // ---------- the button ----------

  Widget _liveButton(GymColors gc, WorkoutSession s, SessionExercise? ex, int i, int j, bool locked,
      SessionSet? picked) {
    if (ex == null || j < 0 || (ex.sets[j].done && !identical(picked, ex.sets[j]))) {
      return _mainAction(gc, ex, i, s.exercises.length, locked);
    }
    final st = ex.sets[j];
    if (st.done) {
      return _guard(
        locked,
        Row(children: [
          Expanded(
            child: PrimaryButton.secondary(
                label: _persian ? 'برداشتن تیک ${_setName(ex, j)}' : t.markSet(j + 1),
                height: 56,
                onTap: () => _untick(i, j, st)),
          ),
          const SizedBox(width: 10),
          SizedBox(width: 116, child: PrimaryButton(label: t.done, height: 56, onTap: () => _pick(null))),
        ]),
      );
    }
    void log() => fit.toggleSet(i, j);

    final holds = fit.runsClock(ex.id) && (st.sec ?? 30) > 0;
    final repHolds = !holds && fit.repHolds(ex.id) && st.counts && st.reps > 0;
    if (holds || repHolds) {
      if (fit.holding && fit.holdEx == i) return _mainAction(gc, ex, i, s.exercises.length, locked);
      return Row(children: [
        Expanded(
          child: PrimaryButton(
            label: _n(holds ? t.startHold(fit.holdLength(ex, st.sec ?? 30)) : t.startRepHold(st.reps, fit.repHoldFor(ex.id))),
            glyph: PhosphorIconsFill.play,
            height: 56,
            onTap: () => holds ? fit.startHold(i, j) : fit.startRepHold(i, j),
          ),
        ),
        const SizedBox(width: 10),
        _guard(locked, _squareButton(gc, PhosphorIconsBold.check, t.markSet(j + 1), log)),
      ]);
    }
    final button = PrimaryButton(
      label: _persian ? 'ثبت ${_setName(ex, j)}' : t.setDone,
      glyph: PhosphorIconsBold.check,
      height: 56,
      onTap: log,
    );
    if (!voiceSupported) return button;
    return Row(children: [
      Expanded(child: button),
      const SizedBox(width: 10),
      _VoiceSetButton(exIdx: i, setIdx: j),
    ]);
  }

  Widget _squareButton(GymColors gc, IconData icon, String label, VoidCallback onTap) => Semantics(
        button: true,
        label: label,
        child: Pressable.builder(
          onTap: onTap,
          builder: (context, down) => Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: down ? gc.pressed(gc.buttonSecond) : gc.buttonSecond,
              borderRadius: BorderRadius.circular(buttonRadius),
            ),
            child: Icon(icon, size: 22, color: gc.pillText, textDirection: TextDirection.ltr),
          ),
        ),
      );

  /// What comes after this exercise in one line, with the way to it and back.
  Widget _nextLine(GymColors gc, WorkoutSession s, int i) {
    final chain = fit.chainAt(i);
    int? next;
    if (chain.length > 1) {
      final order = [...chain.where((k) => k > i), ...chain.where((k) => k < i)];
      next = order.where((k) => s.exercises[k].hasUndone).firstOrNull;
    }
    next ??= fit.pendingAfter(i);
    final rtl = isRtlLanguage;
    Widget arrow(bool forward) {
      final can = forward ? i < s.exercises.length - 1 : i > 0;
      final label = forward ? t.nextExercise : (_persian ? 'حرکت قبلی' : t.previousCol);
      return SizedBox.square(
        dimension: 44,
        child: can
            ? IconButton(
                tooltip: label,
                onPressed: forward ? fit.nextExercise : fit.prevExercise,
                icon: Icon(forward == rtl ? PhosphorIconsBold.caretLeft : PhosphorIconsBold.caretRight,
                    size: 18, color: gc.pillText, textDirection: TextDirection.ltr),
              )
            : null,
      );
    }

    final to = next;
    final text = to == null
        ? (_persian ? 'این آخرین حرکت است' : '')
        : [
            '${_persian ? 'بعدی: ' : ''}${sessionExerciseName(s, s.exercises[to])}',
            for (final v in _summary(s.exercises[to]))
              if ('${v.value} ${v.label}'.trim() case final x when x.isNotEmpty) x,
          ].join(_persian ? '، ' : ', ');
    return Row(children: [
      arrow(false),
      Expanded(
        child: Semantics(
          button: to != null,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: to == null ? null : () => fit.goToExercise(to),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Center(
                heightFactor: 1,
                child: Text(text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: AppTheme.f(14, weight: FontWeight.w400, color: gc.textSecondary, height: 1.5)),
              ),
            ),
          ),
        ),
      ),
      arrow(true),
    ]);
  }

  // ---------- further down ----------

  Widget _addButtons(BuildContext context, int i, SessionExercise? ex) => Row(children: [
        if (ex != null) ...[
          Expanded(child: PrimaryButton.secondary(label: t.addSet, height: 46, onTap: () => fit.addSet(i))),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: PrimaryButton.secondary(
              label: _persian ? '+ ${t.addExercise}' : t.addExercise,
              height: 46,
              onTap: () => showAddToSessionSheet(context)),
        ),
      ]);

  Widget _clockCard(SessionExercise ex) => fit.modeOf(ex.id).isNotEmpty
      ? const SizedBox.shrink()
      : ValueListenableBuilder<Set<String>>(
          valueListenable: _clocks,
          builder: (_, open, _) => _clocksOf == identityHashCode(fit.session) && open.contains(ex.id)
              ? Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: StopwatchCard(key: ValueKey('clock-${ex.id}'), compact: true),
                )
              : const SizedBox.shrink(),
        );

  /// The last time in words: «۳ ست، ۸ تا ۱۰ تکرار، ۷۰ کیلو». Null where the original short form says it better.
  static String? _lastTime(SessionExercise ex, int nth) {
    if (!_persian || fit.modeOf(ex.id).isNotEmpty) return null;
    final sets = [for (final s in fit.lastSetsFor(ex.id, nth)) if (s.counts && s.reps > 0) s];
    if (sets.isEmpty || sets.any((s) => s.sided)) return null;
    String span(Iterable<num> all, String Function(num) show) {
      final low = all.reduce((a, b) => a < b ? a : b), high = all.reduce((a, b) => a > b ? a : b);
      return low == high ? _n(show(low)) : '${_n(show(low))} تا ${_n(show(high))}';
    }

    return [
      '${_n(sets.length)} ست',
      '${span([for (final s in sets) s.reps], (v) => '$v')} تکرار',
      if (sets.any((s) => s.weight > 0))
        '${span([for (final s in sets) s.weight], (v) => fit.weightValueFor(ex.id, v.toDouble()))} ${_unit(fit.unitsFor(ex.id))}',
    ].join('، ');
  }

  /// How it is done, the notes, the last time and the plates: for a look, not for every set.
  Widget _about(BuildContext context, GymColors gc, SessionExercise ex) {
    final def = fit.exerciseById(ex.id);
    final nth = fit.nthInSession(ex);
    final last = fit.lastSummaryFor(ex.id, nth);
    final notes = WorkoutNoteStrip.offers(ex.id, slot: ex.routineSlot);
    final block = fit.blockOf(ex);
    final plates = fit.modeOf(ex.id).isEmpty && !fit.isRepsOnly(ex.id) ? _plateRow(context, gc, ex) : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      LookSection([
        _persian ? 'درباره‌ی این حرکت' : muscleLabel(ex.primary),
        if (block.of > 1) t.routineRepeatTag(block.n, block.of),
      ].join(' · ')),
      SoftCard(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (def != null && fit.demoSize != 'off') ...[
            GestureDetector(
              onTap: () => showExercisePreview(context, def, details: true),
              child: ExerciseMedia(
                  ex: def,
                  height: fit.demoSize == 'small' ? 104 : 170,
                  live: true,
                  loops: fit.demoLoop == 'short' ? 6 : null),
            ),
            const SizedBox(height: 10),
          ],
          if (notes) ...[
            WorkoutNoteStrip(exerciseId: ex.id, slot: ex.routineSlot, onDark: true),
            const SizedBox(height: 8),
          ],
          if (fit.lastSetNotes(ex.id, nth).isNotEmpty) ...[
            LastSetNotes(exerciseId: ex.id, nth: nth),
            const SizedBox(height: 8),
          ],
          if (last != null)
            Semantics(
              button: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => showExerciseHistorySheet(context, ex.id),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Row(children: [
                    Text(_persian ? 'دفعه‌ی قبل' : t.last,
                        style: AppTheme.f(14, weight: FontWeight.w400, color: gc.textSecondary)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(_lastTime(ex, nth) ?? _n(last),
                          textDirection: _lastTime(ex, nth) == null ? TextDirection.ltr : null,
                          textAlign: TextAlign.end,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.f(14, weight: FontWeight.w400, color: gc.text, height: 1.5)),
                    ),
                  ]),
                ),
              ),
            ),
          if (last != null && fit.nextTargetLabel(ex.id) != null) _nextRow(gc, ex.id),
          ?plates,
          if (def != null && fit.demoSize == 'off')
            LinkButton(_persian ? 'آموزش حرکت' : t.moreOptions,
                size: 14, onTap: () => showExercisePreview(context, def, details: true)),
        ]),
      ),
    ]);
  }
}
