import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

enum MatchPhase {
  intro,
  playing,
  finished,
}

class PoolGameScreen extends StatefulWidget {
  const PoolGameScreen({super.key});

  @override
  State<PoolGameScreen> createState() => _PoolGameScreenState();
}

class _PoolGameScreenState extends State<PoolGameScreen>
    with SingleTickerProviderStateMixin {
  static const int _playerOne = 1;
  static const int _playerTwo = 2;

  late final Ticker _ticker;

  Duration _lastTick = Duration.zero;
  Size _boardSize = Size.zero;
  Rect _playRect = Rect.zero;
  List<Pocket> _pockets = const [];

  final List<PoolBall> _balls = [];

  int _currentPlayer = _playerOne;
  int? _playerOneSuit;
  int? _playerTwoSuit;
  bool _gameOver = false;
  bool _showIntro = true;
  String _status = 'Drag on the table to aim and release to shoot.';
  double _power = 0.82;
  double _spin = 0.0;
  bool _vsAi = true;
  bool _soundEnabled = true;
  bool _aiThinking = false;
  String? _winnerMessage;
  MatchPhase _phase = MatchPhase.intro;
  final List<int> _pocketedSolids = [];
  final List<int> _pocketedStripes = [];

  Offset? _aimOrigin;
  Offset? _aimCurrent;
  PoolBall? _hoverBall;
  PoolBall? _predictedTargetBall;
  bool _illegalAim = false;
  ShotState? _shotState;
  Timer? _aiTimer;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick)..start();
  }

  @override
  void dispose() {
    _aiTimer?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    if (!mounted) {
      return;
    }
    if (_lastTick == Duration.zero) {
      _lastTick = elapsed;
      return;
    }

    final dt = (elapsed - _lastTick).inMicroseconds / 1000000.0;
    _lastTick = elapsed;

    if (_boardSize == Size.zero) {
      return;
    }

    _stepPhysics(dt.clamp(0.0, 1 / 30));
    setState(() {});
  }

  void _configureBoard(Size size) {
    if (size == _boardSize) {
      return;
    }

    _boardSize = size;
    final rail = math.min(size.width, size.height) * 0.045;
    _playRect = Rect.fromLTWH(
      rail,
      rail,
      size.width - rail * 2,
      size.height - rail * 2,
    );

    final pocketRadius = math.min(_playRect.width, _playRect.height) * 0.055;
    final insetX = _playRect.width * 0.015;
    final insetY = _playRect.height * 0.02;
    final left = _playRect.left + insetX;
    final right = _playRect.right - insetX;
    final top = _playRect.top + insetY;
    final bottom = _playRect.bottom - insetY;
    final centerX = _playRect.center.dx;

    _pockets = [
      Pocket(Offset(left, top), pocketRadius),
      Pocket(Offset(centerX, top - pocketRadius * 0.15), pocketRadius * 0.9),
      Pocket(Offset(right, top), pocketRadius),
      Pocket(Offset(left, bottom), pocketRadius),
      Pocket(Offset(centerX, bottom + pocketRadius * 0.15), pocketRadius * 0.9),
      Pocket(Offset(right, bottom), pocketRadius),
    ];

    _resetRack(keepIntro: true);
  }

  void _resetRack({bool keepIntro = false}) {
    _aiTimer?.cancel();
    final radius = math.min(_playRect.width, _playRect.height) * 0.022;
    final cueSpawn = Offset(_playRect.left + _playRect.width * 0.25, _playRect.center.dy);
    final rackApex = Offset(_playRect.right - _playRect.width * 0.24, _playRect.center.dy);
    final rowSpacing = radius * 2.04;
    final verticalSpacing = radius * 2.08;

    final order = <int>[
      1,
      11,
      6,
      10,
      15,
      3,
      8,
      5,
      13,
      14,
      2,
      4,
      12,
      9,
      7,
    ];

    _balls
      ..clear()
      ..add(
        PoolBall(
          number: 0,
          position: cueSpawn,
          velocity: Offset.zero,
          radius: radius,
          color: const Color(0xFFF5F5F5),
          isCue: true,
        ),
      );

    var index = 0;
    for (var row = 0; row < 5; row++) {
      for (var column = 0; column <= row; column++) {
        final ball = PoolBall(
          number: order[index],
          position: Offset(
            rackApex.dx + row * rowSpacing,
            rackApex.dy + (column - row / 2) * verticalSpacing,
          ),
          velocity: Offset.zero,
          radius: radius,
          color: _ballColorFor(order[index]),
          isCue: false,
        );
        _balls.add(ball);
        index += 1;
      }
    }

    _pocketedSolids.clear();
    _pocketedStripes.clear();
    _playerOneSuit = null;
    _playerTwoSuit = null;
    _currentPlayer = _playerOne;
    _gameOver = false;
    _status = 'Player 1 to break. Drag on the cloth to line up the shot.';
    _shotState = null;
    _aimOrigin = null;
    _aimCurrent = null;
    _aiThinking = false;
    _winnerMessage = null;
    _gameOver = false;
    _phase = keepIntro ? MatchPhase.intro : MatchPhase.playing;
    _showIntro = keepIntro;
    _hoverBall = null;
    _predictedTargetBall = null;
    _illegalAim = false;
  }

  void _startMatch() {
    setState(() {
      _resetRack();
      _phase = MatchPhase.playing;
      _showIntro = false;
      _maybeScheduleAiTurn();
    });
  }

  void _playSound(SystemSoundType type) {
    if (_soundEnabled) {
      SystemSound.play(type);
    }
  }

  Color _ballColorFor(int number) {
    switch (number) {
      case 1:
        return const Color(0xFFFFD400);
      case 2:
        return const Color(0xFF2B59FF);
      case 3:
        return const Color(0xFFE53935);
      case 4:
        return const Color(0xFF7E57C2);
      case 5:
        return const Color(0xFFFF8F00);
      case 6:
        return const Color(0xFF00ACC1);
      case 7:
        return const Color(0xFF5D4037);
      case 8:
        return const Color(0xFF111111);
      case 9:
        return const Color(0xFFFFD400);
      case 10:
        return const Color(0xFF2B59FF);
      case 11:
        return const Color(0xFFE53935);
      case 12:
        return const Color(0xFF7E57C2);
      case 13:
        return const Color(0xFFFF8F00);
      case 14:
        return const Color(0xFF00ACC1);
      case 15:
        return const Color(0xFF5D4037);
      default:
        return Colors.white;
    }
  }

  void _stepPhysics(double dt) {
    if (_gameOver || _showIntro) {
      return;
    }

    final shot = _shotState ??= ShotState();

    for (final ball in _balls) {
      if (ball.pocketed) {
        continue;
      }
      ball.position += ball.velocity * dt;
      ball.velocity *= math.pow(0.985, dt * 60).toDouble();
      if (ball.isCue && ball.spin.abs() > 0.5 && ball.velocity.distance > 0.5) {
        final curve = Offset(-ball.velocity.dy, ball.velocity.dx);
        final curveDistance = curve.distance;
        if (curveDistance > 0) {
          ball.velocity += curve / curveDistance * ball.spin * dt * 0.004;
        }
      }
      ball.spin *= math.pow(0.94, dt * 60).toDouble();
      if (ball.velocity.distance < 1.5) {
        ball.velocity = Offset.zero;
      }
    }

    _resolveBallCollisions(shot);
    _resolveWallCollisions();
    _handlePockets(shot);

    final anyMoving = _balls.any((ball) => !ball.pocketed && ball.velocity.distance > 0.02);
    if (!anyMoving && shot.hasShotStarted) {
      _finishShot(shot);
      _shotState = null;
      _aimOrigin = null;
      _aimCurrent = null;
      _hoverBall = null;
      _predictedTargetBall = null;
      _illegalAim = false;
    }
  }

  void _resolveWallCollisions() {
    for (final ball in _balls) {
      if (ball.pocketed) {
        continue;
      }

      final nearPocket = _pockets.any((pocket) => (ball.position - pocket.center).distance < pocket.radius * 1.15);
      if (nearPocket) {
        continue;
      }

      final left = _playRect.left + ball.radius;
      final right = _playRect.right - ball.radius;
      final top = _playRect.top + ball.radius;
      final bottom = _playRect.bottom - ball.radius;

      if (ball.position.dx < left) {
        ball.position = Offset(left, ball.position.dy);
        ball.velocity = Offset(ball.velocity.dx.abs(), ball.velocity.dy) * 0.92;
      } else if (ball.position.dx > right) {
        ball.position = Offset(right, ball.position.dy);
        ball.velocity = Offset(-ball.velocity.dx.abs(), ball.velocity.dy) * 0.92;
      }

      if (ball.position.dy < top) {
        ball.position = Offset(ball.position.dx, top);
        ball.velocity = Offset(ball.velocity.dx, ball.velocity.dy.abs()) * 0.92;
      } else if (ball.position.dy > bottom) {
        ball.position = Offset(ball.position.dx, bottom);
        ball.velocity = Offset(ball.velocity.dx, -ball.velocity.dy.abs()) * 0.92;
      }
    }
  }

  void _resolveBallCollisions(ShotState shot) {
    for (var i = 0; i < _balls.length; i++) {
      final ballA = _balls[i];
      if (ballA.pocketed) {
        continue;
      }
      for (var j = i + 1; j < _balls.length; j++) {
        final ballB = _balls[j];
        if (ballB.pocketed) {
          continue;
        }

        final delta = ballB.position - ballA.position;
        final distance = delta.distance;
        final minDistance = ballA.radius + ballB.radius;
        if (distance == 0 || distance >= minDistance) {
          continue;
        }

        final normal = delta / distance;
        final overlap = minDistance - distance;
        final correction = normal * (overlap / 2);

        ballA.position -= correction;
        ballB.position += correction;

        final relativeVelocity = ballA.velocity - ballB.velocity;
        final speed = relativeVelocity.dx * normal.dx + relativeVelocity.dy * normal.dy;
        if (speed > 0) {
          continue;
        }

        final impulse = normal * speed;
        ballA.velocity -= impulse;
        ballB.velocity += impulse;

        if (ballA.isCue && shot.firstContactBall == null) {
          shot.firstContactBall = ballB.number;
        } else if (ballB.isCue && shot.firstContactBall == null) {
          shot.firstContactBall = ballA.number;
        }
      }
    }
  }

  void _handlePockets(ShotState shot) {
    for (final ball in _balls) {
      if (ball.pocketed) {
        continue;
      }

      for (final pocket in _pockets) {
        final distance = (ball.position - pocket.center).distance;
        if (distance > pocket.radius) {
          continue;
        }

        ball.pocketed = true;
        ball.velocity = Offset.zero;
        shot.pocketedBalls.add(ball.number);
        if (ball.number >= 1 && ball.number <= 7 && !_pocketedSolids.contains(ball.number)) {
          _pocketedSolids.add(ball.number);
        } else if (ball.number >= 9 && ball.number <= 15 && !_pocketedStripes.contains(ball.number)) {
          _pocketedStripes.add(ball.number);
        }
        if (ball.isCue) {
          shot.cuePocketed = true;
        }
        break;
      }
    }
  }

  void _finishShot(ShotState shot) {
    if (_gameOver) {
      return;
    }

    final cueBall = _balls.firstWhere((ball) => ball.isCue);
    final foul = _wasFoul(shot);

    if (shot.cuePocketed) {
      cueBall.pocketed = false;
      cueBall.position = Offset(_playRect.left + _playRect.width * 0.25, _playRect.center.dy);
      cueBall.velocity = Offset.zero;
      _status = 'Scratch. Ball in hand for Player ${_currentPlayer == _playerOne ? 2 : 1}.';
      _playSound(SystemSoundType.alert);
      _switchTurn();
      return;
    }

    final objectBalls = shot.pocketedBalls.where((ballNumber) => ballNumber != 0).toList();
    final currentSuit = _suitForPlayer(_currentPlayer);

    if (_playerOneSuit == null && _playerTwoSuit == null && objectBalls.isNotEmpty) {
      final firstAssigned = objectBalls.firstWhere((number) => number != 8, orElse: () => 0);
      if (firstAssigned != 0) {
        final assignedSuit = _suitForBall(firstAssigned);
        _assignSuit(_currentPlayer, assignedSuit);
      }
    }

    if (shot.pocketedBalls.contains(8)) {
      final canShootEight = _hasClearedSuit(_currentPlayer);
      if (canShootEight) {
        _gameOver = true;
        _phase = MatchPhase.finished;
        _winnerMessage = 'Player $_currentPlayer wins the match';
        _status = 'Player $_currentPlayer wins with the 8-ball.';
        _playSound(SystemSoundType.alert);
      } else {
        _gameOver = true;
        _phase = MatchPhase.finished;
        _winnerMessage = 'Player ${_currentPlayer == _playerOne ? 2 : 1} wins';
        _status = 'Illegal 8-ball pocket. Player ${_currentPlayer == _playerOne ? 2 : 1} wins.';
        _playSound(SystemSoundType.alert);
      }
      return;
    }

    if (foul) {
      _status = 'Foul. Player ${_currentPlayer == _playerOne ? 2 : 1} gets the turn.';
      _playSound(SystemSoundType.alert);
      _switchTurn();
      return;
    }

    final legalPocketed = objectBalls.any((number) => _suitForBall(number) == currentSuit);
    final illegalPocketed = objectBalls.isNotEmpty && !legalPocketed;

    if (illegalPocketed || objectBalls.isEmpty) {
      _switchTurn();
      _status = 'Player $_currentPlayer to play.';
    } else {
      _status = 'Player $_currentPlayer continues.';
    }

    _playSound(SystemSoundType.click);
    _maybeScheduleAiTurn();
  }

  bool _wasFoul(ShotState shot) {
    if (shot.firstContactBall == null) {
      return false;
    }

    final currentSuit = _suitForPlayer(_currentPlayer);
    if (currentSuit == null || shot.firstContactBall == 8) {
      return false;
    }

    final firstSuit = _suitForBall(shot.firstContactBall!);
    return firstSuit != currentSuit;
  }

  void _assignSuit(int player, int suit) {
    if (player == _playerOne) {
      _playerOneSuit = suit;
      _playerTwoSuit = suit == 0 ? 1 : 0;
    } else {
      _playerTwoSuit = suit;
      _playerOneSuit = suit == 0 ? 1 : 0;
    }
  }

  bool _hasClearedSuit(int player) {
    final suit = _suitForPlayer(player);
    if (suit == null) {
      return false;
    }

    return _balls
        .where((ball) => !ball.pocketed && !ball.isCue && ball.number != 8)
        .every((ball) => _suitForBall(ball.number) != suit);
  }

  int? _suitForPlayer(int player) {
    if (player == _playerOne) {
      return _playerOneSuit;
    }
    return _playerTwoSuit;
  }

  int _suitForBall(int number) {
    if (number >= 1 && number <= 7) {
      return 0;
    }
    return 1;
  }

  void _switchTurn() {
    _currentPlayer = _currentPlayer == _playerOne ? _playerTwo : _playerOne;
    _maybeScheduleAiTurn();
  }

  void _maybeScheduleAiTurn() {
    _aiTimer?.cancel();
    if (_gameOver || _showIntro || !_vsAi || _currentPlayer != _playerTwo) {
      _aiThinking = false;
      return;
    }

    _aiThinking = true;
    _status = 'Computer thinking...';
    _aiTimer = Timer(const Duration(milliseconds: 700), () {
      if (!mounted || _gameOver || _currentPlayer != _playerTwo) {
        return;
      }
      _performAiShot();
    });
  }

  void _performAiShot() {
    final cueBall = _cueBall();
    if (cueBall == null || cueBall.pocketed) {
      return;
    }

    final target = _chooseAiTargetBall();
    if (target == null) {
      _aiThinking = false;
      return;
    }

    final random = math.Random();
    final aimPoint = target.position + Offset(random.nextDouble() * 10 - 5, random.nextDouble() * 10 - 5);
    final direction = aimPoint - cueBall.position;
    final distance = direction.distance;
    if (distance < 1) {
      _aiThinking = false;
      return;
    }

    final suit = _suitForPlayer(_currentPlayer);
    final shotPower = suit == null ? 1700.0 : 2100.0;
    cueBall.velocity = direction / distance * math.min(distance * 10.0, shotPower);
    _shotState = ShotState()..hasShotStarted = true;
    _aimOrigin = null;
    _aimCurrent = null;
    _aiThinking = false;
    _status = 'Computer shot.';
    _playSound(SystemSoundType.click);
  }

  PoolBall? _chooseAiTargetBall() {
    final suit = _suitForPlayer(_currentPlayer);
    final candidates = _balls.where((ball) {
      if (ball.pocketed || ball.isCue || ball.number == 8) {
        return false;
      }
      if (suit == null) {
        return true;
      }
      return _suitForBall(ball.number) == suit;
    }).toList();

    if (candidates.isEmpty) {
      return null;
    }

    candidates.sort((a, b) {
      final da = (a.position - _cueBall()!.position).distance;
      final db = (b.position - _cueBall()!.position).distance;
      return da.compareTo(db);
    });

    return candidates.first;
  }

  void _takeShot() {
    if (_gameOver || _showIntro) {
      return;
    }

    final cueBall = _balls.firstWhere((ball) => ball.isCue);
    if (cueBall.pocketed) {
      return;
    }

    final from = _aimOrigin ?? cueBall.position;
    final to = _aimCurrent ?? cueBall.position;
    final direction = from - to;
    final distance = direction.distance;
    if (distance < 8) {
      return;
    }

    final power = (_power * 2600).clamp(0.0, 2600.0);
    final velocity = direction / distance * math.min(distance * 8.0, power);

    cueBall.velocity = velocity;
    cueBall.spin = _spin * 180.0;
    _shotState = ShotState()..hasShotStarted = true;
    _status = 'Player $_currentPlayer took the shot.';
    _aimOrigin = null;
    _aimCurrent = null;
  }

  PoolBall? _cueBall() {
    for (final ball in _balls) {
      if (ball.isCue) {
        return ball;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF08294C),
      body: Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment.topCenter,
            radius: 1.35,
            colors: [Color(0xFF123D71), Color(0xFF08294C), Color(0xFF041827)],
          ),
        ),
        child: SafeArea(
          child: Stack(
            children: [
              Positioned(
                left: -40,
                top: -20,
                child: _AmbientBlob(color: const Color(0xFF7CB7FF).withOpacity(0.22), size: 180),
              ),
              Positioned(
                right: -30,
                top: 60,
                child: _AmbientBlob(color: const Color(0xFF6FD3FF).withOpacity(0.16), size: 140),
              ),
              Column(
                children: [
                  _buildHeader(context),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final targetWidth = math.max(0.0, math.min(constraints.maxWidth - 24, 1200.0));
                        final availableHeight = math.max(0.0, constraints.maxHeight - 16);
                        final desiredHeight = targetWidth / 1.76;
                        final targetHeight = math.max(320.0, math.min(availableHeight, desiredHeight));

                        if (targetWidth <= 0 || targetHeight <= 0) {
                          return const SizedBox.shrink();
                        }

                        final boardSize = Size(targetWidth, targetHeight);

                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          _configureBoard(boardSize);
                        });

                        return Center(
                          child: SizedBox(
                            width: boardSize.width,
                            height: boardSize.height,
                            child: _buildTableSurface(),
                          ),
                        );
                      },
                    ),
                  ),
                  _buildFooter(context),
                ],
              ),
              if (_showIntro) _buildIntroOverlay(context),
              if (_gameOver) _buildResultOverlay(context),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final playerOneLabel = _labelForPlayer(_playerOne);
    final playerTwoLabel = _labelForPlayer(_playerTwo);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '8 Ball Pool Club',
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.4,
                        color: const Color(0xFF123A2F),
                      ),
                ),
                const SizedBox(height: 6),
                Text(
                  _status,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: const Color(0xFF4B5F58),
                      ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          _PlayerBadge(
            title: 'Player 1',
            subtitle: playerOneLabel,
            active: _currentPlayer == _playerOne && !_gameOver,
          ),
          const SizedBox(width: 12),
          _PlayerBadge(
            title: 'Player 2',
            subtitle: playerTwoLabel,
            active: _currentPlayer == _playerTwo && !_gameOver,
          ),
        ],
      ),
    );
  }

  Widget _buildTableSurface() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        final cueBall = _cueBall();
        final aimCurrent = _aimCurrent;

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (details) {
            if (_gameOver || _showIntro) {
              return;
            }

            _updateAimState(details.localPosition, cueBall);
            setState(() {});
          },
          onPanUpdate: (details) {
            if (_gameOver || _showIntro || _aimOrigin == null) {
              return;
            }
            _updateAimState(details.localPosition, cueBall);
            setState(() {});
          },
          onTapDown: (details) {
            if (_gameOver || _showIntro) {
              return;
            }
            _updateAimState(details.localPosition, cueBall);
            setState(() {});
          },
          onPanEnd: (_) {
            if (_gameOver || _showIntro || _aimOrigin == null) {
              return;
            }
            _takeShot();
            setState(() {});
          },
          child: CustomPaint(
            size: size,
            painter: PoolTablePainter(
              playRect: _playRect,
              pockets: _pockets,
              balls: _balls,
              aimOrigin: _aimOrigin,
              aimCurrent: aimCurrent,
              hoverBall: _hoverBall,
              targetBall: _predictedTargetBall,
              illegalAim: _illegalAim,
              power: _power,
              boardReady: _boardSize != Size.zero,
            ),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black54,
                    blurRadius: 24,
                    offset: Offset(0, 18),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildFooter(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
      child: Container(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFCFA06A), Color(0xFF9B6336), Color(0xFF6E421E)],
          ),
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: const Color(0xFF5B341A).withOpacity(0.7)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x55000000),
              blurRadius: 30,
              offset: Offset(0, 18),
            ),
          ],
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _WoodGrainPainter(),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Wood Scoreboard',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFFFFF6E8),
                            ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Power, spin and pocketed balls',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: const Color(0xFFFFF1DB).withOpacity(0.85),
                            ),
                      ),
                      const SizedBox(height: 10),
                      SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 6,
                          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 9),
                          activeTrackColor: const Color(0xFFFFD96B),
                          inactiveTrackColor: const Color(0xFF6C4424).withOpacity(0.45),
                          thumbColor: const Color(0xFFFFE8A3),
                          overlayColor: const Color(0x33FFD96B),
                        ),
                        child: Slider(
                          value: _power,
                          min: 0.25,
                          max: 1,
                          onChanged: (value) {
                            setState(() {
                              _power = value;
                            });
                          },
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Spin',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFFFFF6E8),
                            ),
                      ),
                      SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 6,
                          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 9),
                          activeTrackColor: const Color(0xFF7FE5FF),
                          inactiveTrackColor: const Color(0xFF6C4424).withOpacity(0.45),
                          thumbColor: const Color(0xFFDDFBFF),
                          overlayColor: const Color(0x337FE5FF),
                        ),
                        child: Slider(
                          value: _spin,
                          min: -1,
                          max: 1,
                          onChanged: (value) {
                            setState(() {
                              _spin = value;
                            });
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    FilledButton.icon(
                      onPressed: _resetRack,
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('New match'),
                    ),
                    const SizedBox(height: 10),
                    _InfoChip(label: 'Turn', value: 'Player $_currentPlayer'),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                FilterChip(
                  label: const Text('Vs AI'),
                  selected: _vsAi,
                  onSelected: (value) {
                    setState(() {
                      _vsAi = value;
                      _maybeScheduleAiTurn();
                    });
                  },
                ),
                FilterChip(
                  label: const Text('Sound'),
                  selected: _soundEnabled,
                  onSelected: (value) {
                    setState(() {
                      _soundEnabled = value;
                    });
                  },
                ),
                FilterChip(
                  label: const Text('Classic rules'),
                  selected: true,
                  onSelected: null,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                _InfoChip(label: 'Player 1', value: _labelForPlayer(_playerOne)),
                _InfoChip(label: 'Player 2', value: _labelForPlayer(_playerTwo)),
                _InfoChip(label: 'Mode', value: _gameOver ? 'Match ended' : (_vsAi ? 'Vs AI' : '2 Players')),
              ],
            ),
            const SizedBox(height: 14),
            _buildPocketLedger(context),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPocketLedger(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _LedgerCard(
            title: 'Pocketed solids',
            accent: const Color(0xFFFFC93A),
            numbers: _pocketedSolids,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _LedgerCard(
            title: 'Pocketed stripes',
            accent: const Color(0xFF4C7CFF),
            numbers: _pocketedStripes,
          ),
        ),
      ],
    );
  }

  void _updateAimState(Offset localPosition, PoolBall? cueBall) {
    if (cueBall == null) {
      return;
    }

    _hoverBall = _ballAtPosition(localPosition);

    final canAim = (localPosition - cueBall.position).distance < cueBall.radius * 4 || _hoverBall != null;
    if (!canAim) {
      _aimOrigin = null;
      _aimCurrent = null;
      _predictedTargetBall = null;
      _illegalAim = false;
      return;
    }

    _aimOrigin = cueBall.position;
    _aimCurrent = localPosition;
    _shotState ??= ShotState();
    _predictedTargetBall = _predictTargetBall(cueBall, localPosition);
    _illegalAim = _predictedTargetBall != null && !_isBallLegalForCurrentPlayer(_predictedTargetBall!);
    if (_illegalAim && _predictedTargetBall != null) {
      _status = 'Wrong target: use ${_labelForPlayer(_currentPlayer).toLowerCase()} balls.';
    }
  }

  PoolBall? _ballAtPosition(Offset position) {
    for (final ball in _balls.where((ball) => !ball.pocketed)) {
      if ((position - ball.position).distance <= ball.radius * 1.35) {
        return ball;
      }
    }
    return null;
  }

  bool _isBallLegalForCurrentPlayer(PoolBall ball) {
    if (ball.isCue || ball.number == 8) {
      return false;
    }

    final suit = _suitForPlayer(_currentPlayer);
    if (suit == null) {
      return true;
    }
    return _suitForBall(ball.number) == suit;
  }

  PoolBall? _predictTargetBall(PoolBall cueBall, Offset pointerPosition) {
    final direction = cueBall.position - pointerPosition;
    final distance = direction.distance;
    if (distance < 1) {
      return null;
    }

    final shotVector = direction / distance;
    PoolBall? bestBall;
    double bestProjection = double.infinity;

    for (final ball in _balls.where((ball) => !ball.pocketed && !ball.isCue)) {
      final relative = ball.position - cueBall.position;
      final projection = relative.dx * shotVector.dx + relative.dy * shotVector.dy;
      if (projection <= 0) {
        continue;
      }

      final closestPoint = cueBall.position + shotVector * projection;
      final lateralDistance = (ball.position - closestPoint).distance;
      if (lateralDistance <= ball.radius * 1.15 && projection < bestProjection) {
        bestProjection = projection;
        bestBall = ball;
      }
    }

    return bestBall;
  }

  Widget _buildIntroOverlay(BuildContext context) {
    return Positioned.fill(
      child: Container(
        color: const Color(0xFFF3EFE7).withOpacity(0.58),
        alignment: Alignment.center,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 20),
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.92),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: const Color(0xFFB9D0C8)),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x26000000),
                  blurRadius: 40,
                  offset: Offset(0, 20),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '8 Ball Pool Club',
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                        color: const Color(0xFF173A30),
                        fontWeight: FontWeight.w900,
                      ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Drag from the cue ball, release to shoot, and use Spin to add subtle English. The AI can play automatically if enabled.',
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        color: const Color(0xFF4A5B55),
                        height: 1.35,
                      ),
                ),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    FilledButton.icon(
                      onPressed: _startMatch,
                      icon: const Icon(Icons.sports_cricket_rounded),
                      label: const Text('Start match'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _startMatch,
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: const Text('Practice run'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildResultOverlay(BuildContext context) {
    return Positioned.fill(
      child: Container(
        color: Colors.white.withOpacity(0.30),
        alignment: Alignment.center,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 20),
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.96),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: const Color(0xFFB9D0C8)),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x33000000),
                  blurRadius: 36,
                  offset: Offset(0, 18),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Match complete',
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: const Color(0xFF1B8F6B),
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                      ),
                ),
                const SizedBox(height: 8),
                Text(
                  _winnerMessage ?? 'Game over',
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                        color: const Color(0xFF173A30),
                        fontWeight: FontWeight.w900,
                      ),
                ),
                const SizedBox(height: 10),
                Text(
                  _status,
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        color: const Color(0xFF4A5B55),
                        height: 1.35,
                      ),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: _startMatch,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Play again'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _labelForPlayer(int player) {
    final suit = _suitForPlayer(player);
    if (suit == null) {
      return 'Open table';
    }
    return suit == 0 ? 'Solids' : 'Stripes';
  }
}

class _AmbientBlob extends StatelessWidget {
  const _AmbientBlob({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [color, color.withOpacity(0.0)],
        ),
      ),
    );
  }
}

class _WoodGrainPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final base = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0x33FFF3DF), Color(0x001A0C04)],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, base);

    final grainPaint = Paint()
      ..color = const Color(0xFF5A371C).withOpacity(0.12)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;

    for (var i = 0; i < 14; i++) {
      final y = (size.height / 16) * (i + 1);
      final path = Path()
        ..moveTo(0, y)
        ..cubicTo(
          size.width * 0.18,
          y - 6,
          size.width * 0.42,
          y + 10,
          size.width * 0.65,
          y - 4,
        )
        ..cubicTo(
          size.width * 0.78,
          y - 10,
          size.width * 0.90,
          y + 8,
          size.width,
          y,
        );
      canvas.drawPath(path, grainPaint);
    }

    final sheen = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.2, -0.35),
        radius: 1.2,
        colors: [Colors.white.withOpacity(0.12), Colors.transparent],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, sheen);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class PoolTablePainter extends CustomPainter {
  PoolTablePainter({
    required this.playRect,
    required this.pockets,
    required this.balls,
    required this.aimOrigin,
    required this.aimCurrent,
    required this.hoverBall,
    required this.targetBall,
    required this.illegalAim,
    required this.power,
    required this.boardReady,
  });

  final Rect playRect;
  final List<Pocket> pockets;
  final List<PoolBall> balls;
  final Offset? aimOrigin;
  final Offset? aimCurrent;
  final PoolBall? hoverBall;
  final PoolBall? targetBall;
  final bool illegalAim;
  final double power;
  final bool boardReady;

  @override
  void paint(Canvas canvas, Size size) {
    final framePaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFE1A259), Color(0xFFA65F2B), Color(0xFF6D371A), Color(0xFF402010)],
      ).createShader(Offset.zero & size);

    final tablePaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFFF8E79A), Color(0xFFF1D06A), Color(0xFFDEB84D), Color(0xFFC99E36)],
      ).createShader(playRect);

    final cushionRect = RRect.fromRectAndRadius(playRect.inflate(10), const Radius.circular(26));
    final feltRect = RRect.fromRectAndRadius(playRect, const Radius.circular(18));

    canvas.drawRRect(cushionRect, framePaint);
    canvas.drawRRect(feltRect, tablePaint);

    final innerGlow = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.3, -0.3),
        radius: 1.15,
        colors: [Colors.white.withOpacity(0.18), Colors.transparent],
      ).createShader(playRect);
    canvas.drawRRect(feltRect, innerGlow);

    final sheenPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Colors.white.withOpacity(0.10), Colors.transparent, Colors.black.withOpacity(0.10)],
        stops: const [0.0, 0.46, 1.0],
      ).createShader(playRect);
    canvas.drawRRect(feltRect, sheenPaint);

    for (final pocket in pockets) {
      final shadow = Paint()
        ..color = Colors.black.withOpacity(0.52)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
      canvas.drawCircle(pocket.center.translate(0, 2), pocket.radius * 1.05, shadow);

      final rim = Paint()..color = const Color(0xFF120C08);
      canvas.drawCircle(pocket.center, pocket.radius, rim);

      final lip = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.2
        ..color = const Color(0xFF2E2A28).withOpacity(0.22);
      canvas.drawCircle(pocket.center, pocket.radius - 2, lip);
    }

    if (boardReady && aimOrigin != null && aimCurrent != null) {
      _drawAimGuide(canvas);
    }

    if (boardReady && targetBall != null) {
      _drawTargetGuide(canvas, targetBall!);
    }

    if (boardReady && illegalAim && hoverBall != null) {
      _drawIllegalBadge(canvas, hoverBall!);
    }

    for (final ball in balls.where((ball) => ball.pocketed)) {
      _drawBall(canvas, ball, pocketed: true);
    }
    for (final ball in balls.where((ball) => !ball.pocketed)) {
      _drawBall(canvas, ball, pocketed: false);
    }

    final railOverlay = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..color = const Color(0xFF7A3E1B).withOpacity(0.35);
    canvas.drawRRect(feltRect, railOverlay);
  }

  void _drawAimGuide(Canvas canvas) {
    final from = aimOrigin!;
    final to = aimCurrent!;
    final direction = from - to;
    final distance = direction.distance;
    if (distance < 4) {
      return;
    }

    final normalized = direction / distance;
    final maxLine = math.min(560.0, playRect.width * 0.55);
    final lineLength = math.min(distance * 3.2, maxLine).toDouble();
    final endPoint = from + normalized * lineLength;
    final guidePaint = Paint()
      ..color = Colors.white.withOpacity(0.95)
      ..strokeWidth = 3.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(from, endPoint, guidePaint);

    final glowPaint = Paint()
      ..color = Colors.white.withOpacity(0.22)
      ..strokeWidth = 8
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(from, endPoint, glowPaint);

    _drawArrowHead(canvas, endPoint, normalized, Colors.white.withOpacity(0.98));
    _drawArrowHead(canvas, from + normalized * 24, normalized * -1, const Color(0xFF0E7A56).withOpacity(0.92));

    final endpointRing = Paint()
      ..color = const Color(0xFFFFFFFF).withOpacity(0.95)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    canvas.drawCircle(endPoint, 9, endpointRing);

    final powerStrength = power.clamp(0.0, 1.0);
    final powerPaint = Paint()
      ..color = const Color(0xFFFFD94A).withOpacity(0.96)
      ..strokeWidth = 10
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final powerLength = 72 + powerStrength * 190;
    canvas.drawLine(from, from + normalized * powerLength, powerPaint);

    final powerGlow = Paint()
      ..color = const Color(0xFFFFE47A).withOpacity(0.24)
      ..strokeWidth = 15
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(from, from + normalized * powerLength, powerGlow);

    final powerEnd = from + normalized * powerLength;
    canvas.drawCircle(powerEnd, 8, Paint()..color = const Color(0xFFFFFFFF));

    final ringPaint = Paint()
      ..color = Colors.white.withOpacity(0.42)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    canvas.drawCircle(from, 16, ringPaint);
  }

  void _drawTargetGuide(Canvas canvas, PoolBall ball) {
    final direction = ball.position - (aimOrigin ?? ball.position);
    final length = direction.distance;
    if (length < 1) {
      return;
    }

    final normalized = direction / length;
    final reboundEnd = ball.position + normalized * (ball.radius * 3.2);
    final reboundPaint = Paint()
      ..color = illegalAim ? const Color(0xFFFF4F6D) : const Color(0xFF1B8F6B)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(ball.position, reboundEnd, reboundPaint);
    _drawArrowHead(canvas, reboundEnd, normalized, illegalAim ? const Color(0xFFFF4F6D) : const Color(0xFF1B8F6B));
  }

  void _drawIllegalBadge(Canvas canvas, PoolBall ball) {
    final badgeCenter = ball.position.translate(ball.radius * 0.95, -ball.radius * 0.95);
    final badgePaint = Paint()..color = const Color(0xFFFF4F6D);
    canvas.drawCircle(badgeCenter, ball.radius * 0.42, badgePaint);

    final textPainter = TextPainter(
      text: const TextSpan(
        text: '!',
        style: TextStyle(
          color: Colors.white,
          fontSize: 15,
          fontWeight: FontWeight.w900,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    textPainter.paint(canvas, badgeCenter - Offset(textPainter.width / 2, textPainter.height / 2));
  }

  void _drawArrowHead(Canvas canvas, Offset tip, Offset direction, Color color) {
    final length = direction.distance;
    if (length == 0) {
      return;
    }

    final unit = direction / length;
    final perpendicular = Offset(-unit.dy, unit.dx);
    final base = tip - unit * 14;
    final left = base + perpendicular * 7;
    final right = base - perpendicular * 7;

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    final path = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(left.dx, left.dy)
      ..lineTo(right.dx, right.dy)
      ..close();
    canvas.drawPath(path, paint);
  }

  void _drawBall(Canvas canvas, PoolBall ball, {required bool pocketed}) {
    final shadowPaint = Paint()
      ..color = Colors.black.withOpacity(pocketed ? 0.12 : 0.24)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);

    final offset = pocketed ? const Offset(0, 0) : const Offset(2, 4);
    canvas.drawCircle(ball.position + offset, ball.radius * 1.05, shadowPaint);

    final bodyPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.35, -0.45),
        radius: 0.9,
        colors: pocketed
            ? [ball.color.withOpacity(0.20), ball.color.withOpacity(0.10)]
            : [ball.color.withOpacity(1.0), ball.color.withOpacity(0.94)],
      ).createShader(Rect.fromCircle(center: ball.position, radius: ball.radius));
    canvas.drawCircle(ball.position, ball.radius, bodyPaint);

    final highlightPaint = Paint()
      ..color = Colors.white.withOpacity(pocketed ? 0.14 : 0.46);
    canvas.drawCircle(ball.position.translate(-ball.radius * 0.3, -ball.radius * 0.35), ball.radius * 0.22, highlightPaint);

    if (!ball.isCue) {
      if (ball.number == 8) {
        canvas.drawCircle(ball.position, ball.radius * 0.58, Paint()..color = const Color(0xFF111111));
      } else {
        final stripeCenter = Rect.fromCenter(center: ball.position, width: ball.radius * 1.55, height: ball.radius * 0.92);
        final stripePaint = Paint()..color = Colors.white.withOpacity(0.92);
        canvas.drawRRect(
          RRect.fromRectAndRadius(stripeCenter, Radius.circular(ball.radius * 0.45)),
          stripePaint,
        );
        final stripeColor = Paint()
          ..color = ball.number <= 7 ? ball.color.withOpacity(0.96) : ball.color.withOpacity(0.96)
          ..style = PaintingStyle.stroke
          ..strokeWidth = ball.radius * 0.42;
        canvas.drawLine(
          ball.position.translate(-ball.radius * 0.72, 0),
          ball.position.translate(ball.radius * 0.72, 0),
          stripeColor,
        );
      }
    }

    final textPainter = TextPainter(
      text: TextSpan(
        text: ball.isCue ? '' : '${ball.number}',
        style: TextStyle(
          color: ball.number == 8 ? Colors.white : const Color(0xFF111111),
          fontSize: ball.radius * 0.9,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(minWidth: 0, maxWidth: ball.radius * 1.8);
    textPainter.paint(
      canvas,
      ball.position - Offset(textPainter.width / 2, textPainter.height / 2),
    );

    if (ball.isCue) {
      final cueRing = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..color = Colors.black.withOpacity(0.18);
      canvas.drawCircle(ball.position, ball.radius, cueRing);
    }

    if (ball == hoverBall || ball == targetBall) {
      final ringPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = ball.radius * 0.12
        ..color = (ball == targetBall && illegalAim) ? const Color(0xFFFF4F6D) : const Color(0xFFF0B74A).withOpacity(0.9);
      canvas.drawCircle(ball.position, ball.radius * 1.05, ringPaint);
    }
  }

  @override
  bool shouldRepaint(covariant PoolTablePainter oldDelegate) {
    return true;
  }
}

class _PlayerBadge extends StatelessWidget {
  const _PlayerBadge({required this.title, required this.subtitle, required this.active});

  final String title;
  final String subtitle;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: active ? const Color(0xFFDDF4EA) : Colors.white.withOpacity(0.78),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: active ? const Color(0xFF1B8F6B) : const Color(0xFFB5CCC3)),
        boxShadow: [
          BoxShadow(
            color: active ? const Color(0x331B8F6B) : const Color(0x22000000),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFF173A30),
                ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: const Color(0xFF4A5B55),
                ),
          ),
        ],
      ),
    );
  }
}

class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.82),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color(0xFFB5CCC3)),
      ),
      child: RichText(
        text: TextSpan(
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: const Color(0xFF4A5B55)),
          children: [
            TextSpan(
              text: '$label: ',
              style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF173A30)),
            ),
            TextSpan(text: value),
          ],
        ),
      ),
    );
  }
}

class _LedgerCard extends StatelessWidget {
  const _LedgerCard({required this.title, required this.accent, required this.numbers});

  final String title;
  final Color accent;
  final List<int> numbers;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.86),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: accent.withOpacity(0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: const Color(0xFF173A30),
                  fontWeight: FontWeight.w800,
                ),
          ),
          const SizedBox(height: 8),
          if (numbers.isEmpty)
            Text(
              'None yet',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: const Color(0xFF4A5B55),
                  ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: numbers
                  .map(
                    (number) => Container(
                      width: 30,
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: accent.withOpacity(0.16),
                        shape: BoxShape.circle,
                        border: Border.all(color: accent.withOpacity(0.7)),
                      ),
                      child: Text(
                        '$number',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: const Color(0xFF173A30),
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                    ),
                  )
                  .toList(),
            ),
        ],
      ),
    );
  }
}

class PoolBall {
  PoolBall({
    required this.number,
    required this.position,
    required this.velocity,
    required this.radius,
    required this.color,
    required this.isCue,
  });

  final int number;
  Offset position;
  Offset velocity;
  final double radius;
  final Color color;
  final bool isCue;
  bool pocketed = false;
  double spin = 0;
}

class Pocket {
  const Pocket(this.center, this.radius);

  final Offset center;
  final double radius;
}

class ShotState {
  bool hasShotStarted = false;
  int? firstContactBall;
  bool cuePocketed = false;
  final List<int> pocketedBalls = [];
}
