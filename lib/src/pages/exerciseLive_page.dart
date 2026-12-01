import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_application/src/components/exercise_live/dialogs/exercise_live_dialogs.dart';
import 'package:flutter_application/src/components/exercise_live/exercise_details_expansion_card.dart';
import 'package:flutter_application/src/components/exercise_live/exercise_sets_table.dart';
import 'package:flutter_application/src/components/exercise_live/rest_timer_card.dart';
import 'package:flutter_application/src/components/exercise_live/workout_live_header.dart';
import 'package:flutter_application/src/components/exercise_live/workout_set_model.dart';
import 'package:flutter_application/src/services/firebase_services.dart';
import 'package:vibration/vibration.dart';

/// Screen representing US-05 Modo Entrenamiento en Vivo y Rest Timer (Node ID: u5Scr)
/// Clean, modular, and styled using Material 3 ColorScheme from Theme.of(context).colorScheme
class ExerciseLivePage extends StatefulWidget {
  final Map<String, dynamic> exercise;
  final String? uid;
  final String? profileId;
  final String? rutinaId;
  final int? exerciseIndex;

  const ExerciseLivePage({
    super.key,
    required this.exercise,
    this.uid,
    this.profileId,
    this.rutinaId,
    this.exerciseIndex,
  });

  @override
  State<ExerciseLivePage> createState() => _ExerciseLivePageState();
}

class _ExerciseLivePageState extends State<ExerciseLivePage> {
  // Exercise live timer state
  bool _isWorkoutStarted = false;
  int _workoutElapsedSeconds = 0;
  Timer? _workoutTimer;

  // Rest timer state
  late int _restTotalSeconds;
  late int _restSecondsRemaining;
  bool _isRestRunning = false;
  Timer? _restTimer;

  // Haptic state
  bool _isHapticOn = true;

  // Sets calculated from parameters
  late List<WorkoutSetItem> _sets;

  @override
  void initState() {
    super.initState();
    _initDataFromExercise();
  }

  void _initDataFromExercise() {
    _restTotalSeconds = ExerciseDataParser.parseSeconds(
      widget.exercise['descanso'],
    );
    _restSecondsRemaining = _restTotalSeconds;
    _sets = ExerciseDataParser.createInitialSets(widget.exercise);
  }

  void _startWorkout() {
    setState(() => _isWorkoutStarted = true);

    _workoutTimer?.cancel();
    _workoutTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (mounted) {
        setState(() => _workoutElapsedSeconds++);
      }
    });
  }

  void _startRestTimer() {
    if (!_isWorkoutStarted) {
      _startWorkout();
    }

    _restTimer?.cancel();
    setState(() => _isRestRunning = true);

    _restTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      if (_restSecondsRemaining > 0 && _isRestRunning) {
        setState(() => _restSecondsRemaining--);
      } else {
        timer.cancel();
        _onRestFinished();
      }
    });
  }

  /// Llamado cuando el timer llega a 0: vibra (si haptic está activo) y completa el descanso.
  Future<void> _onRestFinished() async {
    if (_isHapticOn) {
      final hasVibrator = await Vibration.hasVibrator();
      if (hasVibrator) {
        // Patrón: tres pulsos cortos para indicar fin de descanso
        Vibration.vibrate(pattern: [0, 400, 150, 400, 150, 400]);
      }
    }
    _onRestCompletedOrCancelled();
  }

  /// Si el descanso termina o el usuario lo reinicia/cancela:
  /// Se marca la serie activa como completada automáticamente y pasa a la siguiente.
  void _onRestCompletedOrCancelled() {
    setState(() {
      _isRestRunning = false;
      _restSecondsRemaining = _restTotalSeconds;

      // Marcar la serie que estaba activa como completada
      final activeIndex = _sets.indexWhere((s) => s.isActive && !s.isCompleted);
      final targetIndex = activeIndex != -1
          ? activeIndex
          : _sets.indexWhere((s) => !s.isCompleted);

      if (targetIndex != -1) {
        _sets[targetIndex].isCompleted = true;
        _sets[targetIndex].isActive = false;

        // Seleccionar la siguiente serie incompleta
        final nextIndex = _sets.indexWhere((s) => !s.isCompleted);
        if (nextIndex != -1) {
          for (int i = 0; i < _sets.length; i++) {
            _sets[i].isActive = (i == nextIndex);
          }
        }
      }
    });

    _checkAllSetsCompleted();
  }

  /// Si el usuario termina o reinicia el descanso antes
  void _resetOrSkipRest() {
    _restTimer?.cancel();
    _onRestCompletedOrCancelled();
  }

  void _checkAllSetsCompleted() {
    final allCompleted = _sets.every((s) => s.isCompleted);
    if (allCompleted) {
      _finalizarEjercicioCompleto();
    }
  }

  Future<void> _finalizarEjercicioCompleto() async {
    _workoutTimer?.cancel();
    _restTimer?.cancel();

    if (!mounted) return;

    final marcarCompletado = await ExerciseCompletedDialog.show(context);

    if (marcarCompletado != null) {
      await _persistirFinalizacion(marcarCompletado: marcarCompletado);
      await _guardarHistorialSesion(marcarCompletado: marcarCompletado);
    }

    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _persistirFinalizacion({required bool marcarCompletado}) async {
    if (widget.uid == null ||
        widget.profileId == null ||
        widget.rutinaId == null) {
      return;
    }

    final updatedExercise = Map<String, dynamic>.from(widget.exercise);
    updatedExercise['finalizado'] = marcarCompletado;

    try {
      await updateEjercicioEnRutina(
        uid: widget.uid!,
        profileId: widget.profileId!,
        rutinaId: widget.rutinaId!,
        ejercicioActualizado: updatedExercise,
        ejercicioIndex: widget.exerciseIndex,
      );
      // Si todos los ejercicios están finalizados, marcar la rutina como completa
      await checkAndFinalizarRutina(
        uid: widget.uid!,
        profileId: widget.profileId!,
        rutinaId: widget.rutinaId!,
      );
    } catch (e) {
      debugPrint('Error al persistir ejercicio: $e');
    }
  }

  Future<void> _guardarHistorialSesion({required bool marcarCompletado}) async {
    String? resolvedUid = widget.uid;
    String? resolvedProfileId = widget.profileId;

    if (resolvedUid == null || resolvedUid.isEmpty) {
      resolvedUid = FirebaseAuth.instance.currentUser?.uid;
    }
    if (resolvedProfileId == null || resolvedProfileId.isEmpty) {
      if (resolvedUid != null) {
        resolvedProfileId = await getPerfilActivoId(resolvedUid);
      }
    }

    if (resolvedUid == null || resolvedProfileId == null) {
      debugPrint(
        'No se pudo guardar historial: uid o profileId no disponibles',
      );
      return;
    }

    final mins = (_workoutElapsedSeconds ~/ 60).toString().padLeft(2, '0');
    final secs = (_workoutElapsedSeconds % 60).toString().padLeft(2, '0');

    final sesionData = <String, dynamic>{
      'ejercicioId': widget.exercise['id'] ?? '',
      'ejercicioNombre': widget.exercise['name'] ?? 'Ejercicio',
      'ejercicioImage': widget.exercise['image'] ?? '',
      'ejercicioGrupo': widget.exercise['group'] ?? '',
      'rutinaId': widget.rutinaId ?? '',
      'duracionSegundos': _workoutElapsedSeconds,
      'totalSeries': _sets.length,
      //'seriesCompletadas': _sets.where((s) => s.isCompleted).length,
      'descanso': widget.exercise['descanso'] ?? '60 seg',
      'series': _sets
          .map(
            (s) => {
              'set': s.setNumber,
              'weight': s.weight,
              'reps': s.reps,
              //'isCompleted': s.isCompleted,
            },
          )
          .toList(),
    };

    try {
      await guardarHistorialSesion(
        uid: resolvedUid,
        profileId: resolvedProfileId,
        sesion: sesionData,
      );
    } catch (e) {
      debugPrint('Error al guardar historial de sesión: $e');
    }
  }

  void _adjustRestTime(int deltaSeconds) {
    setState(() {
      _restSecondsRemaining += deltaSeconds;
      if (_restSecondsRemaining < 0) _restSecondsRemaining = 0;
    });
  }

  void _toggleHaptic() {
    setState(() => _isHapticOn = !_isHapticOn);
  }

  void _handleToggleSet(int index) {
    setState(() {
      final current = _sets[index];
      current.isCompleted = !current.isCompleted;

      if (current.isCompleted) {
        current.isActive = false;
        final nextIndex = _sets.indexWhere((s) => !s.isCompleted);
        if (nextIndex != -1) {
          for (int i = 0; i < _sets.length; i++) {
            _sets[i].isActive = (i == nextIndex);
          }
        }
      } else {
        current.isActive = true;
      }
    });

    _checkAllSetsCompleted();
  }

  void _handleAddSet() {
    setState(() {
      final lastSet = _sets.isNotEmpty ? _sets.last : null;
      final newSetNumber = _sets.length + 1;
      final newWeight = lastSet?.weight ?? 40.0;
      final newReps = lastSet?.reps ?? 10;

      _sets.add(
        WorkoutSetItem(
          setNumber: newSetNumber,
          previous: '${newWeight.toStringAsFixed(1)} kg x $newReps',
          weight: newWeight,
          reps: newReps,
          isCompleted: false,
          isActive: !_sets.any((s) => s.isActive && !s.isCompleted),
        ),
      );
    });
  }

  Future<void> _editWeight(int index) async {
    final newWeight = await EditWeightDialog.show(
      context,
      initialWeight: _sets[index].weight,
    );

    if (newWeight != null && mounted) {
      setState(() => _sets[index].weight = newWeight);
    }
  }

  Future<void> _editReps(int index) async {
    final newReps = await EditRepsDialog.show(
      context,
      initialReps: _sets[index].reps,
    );

    if (newReps != null && mounted) {
      setState(() => _sets[index].reps = newReps);
    }
  }

  Future<void> _handleHeaderAction() async {
    if (!_isWorkoutStarted) {
      _startWorkout();
      return;
    }

    final confirmed = await ConfirmFinishDialog.show(
      context,
      completedSets: _sets.where((s) => s.isCompleted).length,
      totalSets: _sets.length,
    );

    if (confirmed == true && mounted) {
      final allDone = _sets.every((s) => s.isCompleted);
      if (allDone) {
        await _finalizarEjercicioCompleto();
      } else {
        _workoutTimer?.cancel();
        _restTimer?.cancel();
        await _guardarHistorialSesion(marcarCompletado: false);
        if (mounted) {
          Navigator.of(context).pop();
        }
      }
    }
  }

  String _formatWorkoutElapsed() {
    if (!_isWorkoutStarted) {
      return 'DURACIÓN • ${widget.exercise['tiempo'] ?? "15 Min"}';
    }
    final mins = (_workoutElapsedSeconds ~/ 60).toString();
    final secs = (_workoutElapsedSeconds % 60).toString().padLeft(2, '0');
    return 'EN VIVO • $mins:$secs MIN';
  }

  @override
  void dispose() {
    _workoutTimer?.cancel();
    _restTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final exercise = widget.exercise;

    final activeSet = _sets.firstWhere(
      (s) => s.isActive,
      orElse: () =>
          _sets.firstWhere((s) => !s.isCompleted, orElse: () => _sets.last),
    );

    final nextSetText =
        'Siguiente: Serie ${activeSet.setNumber} con ${activeSet.weight.toStringAsFixed(1)} kg';
    final exerciseName = exercise['name'] ?? 'Ejercicio';
    final exerciseDescanso = exercise['descanso'] ?? '60 seg';

    return Scaffold(
      backgroundColor: colors.surface,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. Header Live Workout (Node u5Header)
              WorkoutLiveHeader(
                title: exerciseName,
                liveText: _formatWorkoutElapsed(),
                actionText: _isWorkoutStarted ? 'Finalizar' : 'Iniciar',
                isWorkoutActive: _isWorkoutStarted,
                onActionPressed: _handleHeaderAction,
                showBackButton: true,
                onBackPressed: () => Navigator.of(context).maybePop(),
              ),

              const SizedBox(height: 18),

              // 2. Rest Timer Card (Node u5TimerOverlayCard)
              RestTimerCard(
                title: 'DESCANSO • ${exerciseName.toUpperCase()}',
                secondsRemaining: _restSecondsRemaining,
                totalSeconds: _restTotalSeconds,
                nextSetText: nextSetText,
                hapticText: _isHapticOn ? 'Vibración On' : 'Vibración Off',
                isHapticActive: _isHapticOn,
                isTimerRunning: _isRestRunning,
                onToggleHaptic: _toggleHaptic,
                onMinus15: () => _adjustRestTime(-15),
                onPlus30: () => _adjustRestTime(30),
                onStartRest: _startRestTimer,
                onResetOrSkipRest: _resetOrSkipRest,
              ),

              const SizedBox(height: 18),

              // 3. Ejercicio 1 Live Table (Node u5Ex1Sec)
              ExerciseSetsTable(
                exerciseName: '1. $exerciseName',
                exerciseSubtitle:
                    '${_sets.length} series • ${exercise['reps'] ?? "10-12"} reps • Descanso $exerciseDescanso',
                sets: _sets,
                onToggleSet: _handleToggleSet,
                onTapWeight: _editWeight,
                onTapReps: _editReps,
                onAddSet: _handleAddSet,
              ),

              const SizedBox(height: 18),

              // 4. Detalle / Preview del Ejercicio (Node u5Ex2Sec)
              ExerciseDetailsExpansionCard(
                estimatedTime: exercise['tiempo'] ?? '15 Minutos',
                imagePath: exercise['image'] as String?,
                description: exercise['description'] as String?,
                exercise: exercise,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
