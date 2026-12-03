import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  final schemes = await _loadSystemSchemes();
  runApp(
    ByteSweeperApp(
      initialLight: schemes.$1,
      initialDark: schemes.$2,
    ),
  );
}

Future<(ColorScheme, ColorScheme)> _loadSystemSchemes() async {
  const fallbackSeed = Color(0xFF3584E4);

  final corePalette = await DynamicColorPlugin.getCorePalette();
  if (corePalette != null) {
    return (
      corePalette.toColorScheme(brightness: Brightness.light),
      corePalette.toColorScheme(brightness: Brightness.dark),
    );
  }

  final accentColor = await DynamicColorPlugin.getAccentColor();
  final seed = accentColor ?? fallbackSeed;

  return (
    ColorScheme.fromSeed(seedColor: seed, brightness: Brightness.light),
    ColorScheme.fromSeed(seedColor: seed, brightness: Brightness.dark),
  );
}

class LevelConfig {
  final String name;
  final int rows;
  final int cols;
  final int glitches;
  final int encryptedTiles;
  final bool isTutorial;
  final bool isOverclock;
  final bool isDaily;
  final bool isCustom;
  final bool isBlitz;

  const LevelConfig({
    required this.name,
    required this.rows,
    required this.cols,
    required this.glitches,
    this.encryptedTiles = 0,
    this.isTutorial = false,
    this.isOverclock = false,
    this.isDaily = false,
    this.isCustom = false,
    this.isBlitz = false,
  });
}

const LevelConfig kBlitzLevel = LevelConfig(
  name: 'Blitz Mode',
  rows: 8,
  cols: 8,
  glitches: 10,
  isBlitz: true,
);

const List<LevelConfig> kLevels = [
  LevelConfig(
    name: 'Sector 00: Tutorial',
    rows: 6,
    cols: 6,
    glitches: 4,
    encryptedTiles: 1,
    isTutorial: true,
  ),
  LevelConfig(name: 'Sector 01: Boot Cache', rows: 6, cols: 6, glitches: 5),
  LevelConfig(name: 'Sector 02: User Space', rows: 8, cols: 8, glitches: 10),
  LevelConfig(name: 'Sector 03: Data Stream', rows: 9, cols: 9, glitches: 14),
  LevelConfig(
    name: 'Sector 04: Cloud Relay',
    rows: 10,
    cols: 10,
    glitches: 18,
    encryptedTiles: 4,
  ),
  LevelConfig(
    name: 'Sector 05: Core Matrix',
    rows: 12,
    cols: 12,
    glitches: 26,
    encryptedTiles: 7,
  ),
  LevelConfig(
    name: 'Sector 06: Overclock',
    rows: 12,
    cols: 12,
    glitches: 28,
    encryptedTiles: 8,
    isOverclock: true,
  ),
];

const LevelConfig kDailyLevel = LevelConfig(
  name: 'Daily Challenge',
  rows: 10,
  cols: 10,
  glitches: 18,
  encryptedTiles: 4,
  isDaily: true,
);

/// Generates retro 8-bit PCM WAV sound effects and arpeggios in memory.
class ArcadeAudio {
  bool muted = false;
  late final Map<String, Uint8List> _sounds;

  ArcadeAudio() {
    _sounds = {
      'click': _generateTone(freq: 520, duration: 0.04, volume: 0.25),
      'crack': _generateSweep(
        startFreq: 760,
        endFreq: 420,
        duration: 0.08,
        square: true,
      ),
      'flag': _generateTone(freq: 340, duration: 0.06, volume: 0.30),
      'energy': _generateArpeggio(
        freqs: [660, 990],
        noteDuration: 0.045,
        volume: 0.22,
      ),
      'error': _generateSweep(
        startFreq: 165,
        endFreq: 120,
        duration: 0.14,
        volume: 0.28,
        square: true,
      ),
      'warp': _generateSweep(startFreq: 400, endFreq: 880, duration: 0.14),
      'ability': _generateSweep(startFreq: 600, endFreq: 1200, duration: 0.15),
      'emp': _generateSweep(
        startFreq: 1100,
        endFreq: 260,
        duration: 0.24,
        square: true,
      ),
      'hit': _generateSweep(
        startFreq: 220,
        endFreq: 75,
        duration: 0.28,
        square: true,
      ),
      'win': _generateArpeggio(
        freqs: [523.25, 659.25, 783.99, 1046.50],
        noteDuration: 0.085,
        volume: 0.28,
      ),
    };
  }

  late final List<AudioPlayer> _pool = List.generate(4, (_) {
    final p = AudioPlayer();
    p.setPlayerMode(PlayerMode.lowLatency);
    p.setReleaseMode(ReleaseMode.stop);
    return p;
  });
  int _poolIdx = 0;

  void play(String name) {
    if (muted) return;
    final bytes = _sounds[name];
    if (bytes == null) return;

    final player = _pool[_poolIdx];
    _poolIdx = (_poolIdx + 1) % _pool.length;
    player.play(BytesSource(bytes));
  }

  void dispose() {
    for (final p in _pool) {
      p.dispose();
    }
  }

  Uint8List _generateTone({
    required double freq,
    required double duration,
    double volume = 0.3,
    int sampleRate = 22050,
  }) {
    final nSamples = (sampleRate * duration).toInt();
    final pcm = Int16List(nSamples);
    for (int i = 0; i < nSamples; i++) {
      final env = 1.0 - (i / nSamples);
      final val = sin(2 * pi * freq * (i / sampleRate));
      pcm[i] = (val * 32767 * volume * env).round().clamp(-32768, 32767);
    }
    return _wrapWav(pcm, sampleRate);
  }

  Uint8List _generateArpeggio({
    required List<double> freqs,
    required double noteDuration,
    double volume = 0.28,
    int sampleRate = 22050,
  }) {
    final samplesPerNote = (sampleRate * noteDuration).toInt();
    final totalSamples = samplesPerNote * freqs.length;
    final pcm = Int16List(totalSamples);

    for (int n = 0; n < freqs.length; n++) {
      final freq = freqs[n];
      final offset = n * samplesPerNote;
      final isLast = n == freqs.length - 1;
      for (int i = 0; i < samplesPerNote; i++) {
        final progress = i / samplesPerNote;
        final env = isLast ? (1.0 - progress * 0.85) : (1.0 - progress * 0.45);
        final s = sin(2 * pi * freq * (i / sampleRate));
        final overtone = sin(4 * pi * freq * (i / sampleRate)) * 0.25;
        pcm[offset + i] = ((s + overtone) * 32767 * volume * env)
            .round()
            .clamp(-32768, 32767);
      }
    }
    return _wrapWav(pcm, sampleRate);
  }

  Uint8List _generateSweep({
    required double startFreq,
    required double endFreq,
    required double duration,
    double volume = 0.3,
    bool square = false,
    int sampleRate = 22050,
  }) {
    final nSamples = (sampleRate * duration).toInt();
    final pcm = Int16List(nSamples);
    double phase = 0.0;
    for (int i = 0; i < nSamples; i++) {
      final progress = i / nSamples;
      final freq = startFreq + (endFreq - startFreq) * progress;
      phase += (2 * pi * freq) / sampleRate;
      final s = sin(phase);
      final raw = square ? (s >= 0 ? 1.0 : -1.0) : s;
      pcm[i] = (raw * 32767 * volume * (1.0 - progress * 0.5))
          .round()
          .clamp(-32768, 32767);
    }
    return _wrapWav(pcm, sampleRate);
  }

  Uint8List _wrapWav(Int16List pcm, int sampleRate) {
    final dataSize = pcm.lengthInBytes;
    final header = ByteData(44);

    header.setUint32(0, 0x52494646, Endian.big); // "RIFF"
    header.setUint32(4, 36 + dataSize, Endian.little);
    header.setUint32(8, 0x57415645, Endian.big); // "WAVE"

    header.setUint32(12, 0x666d7420, Endian.big); // "fmt "
    header.setUint32(16, 16, Endian.little); // PCM chunk size
    header.setUint16(20, 1, Endian.little); // AudioFormat = 1 (PCM)
    header.setUint16(22, 1, Endian.little); // NumChannels = 1
    header.setUint32(24, sampleRate, Endian.little);
    header.setUint32(28, sampleRate * 2, Endian.little); // ByteRate
    header.setUint16(32, 2, Endian.little); // BlockAlign
    header.setUint16(34, 16, Endian.little); // BitsPerSample

    header.setUint32(36, 0x64617461, Endian.big); // "data"
    header.setUint32(40, dataSize, Endian.little);

    final out = Uint8List(44 + dataSize);
    out.setRange(0, 44, header.buffer.asUint8List());
    out.setRange(44, 44 + dataSize, pcm.buffer.asUint8List());
    return out;
  }
}

class Tile {
  final int r;
  final int c;
  bool isGlitch = false;
  bool revealed = false;
  bool triggeredGlitch = false;
  bool warpTriggered = false;
  bool empLocked = false;
  bool flagged = false;
  bool scanned = false;
  bool scannedGlitch = false;
  bool patched = false;

  /// 0 = normal, 2 = full firewall encryption
  int encryptionLayers = 0;

  int adjacentGlitches = 0;
  bool isLiarTile = false;
  int revealDelayMs = 0;
  (int, int)? warpTarget;

  Tile(this.r, this.c);
}

enum BossAnomaly {
  packetStorm,
  blackoutSector,
  mirrorMatrix,
}

extension BossAnomalyInfo on BossAnomaly {
  String get title => switch (this) {
        BossAnomaly.packetStorm => 'Packet Storm',
        BossAnomaly.blackoutSector => 'Blackout Sector',
        BossAnomaly.mirrorMatrix => 'Mirror Matrix',
      };

  String get icon => switch (this) {
        BossAnomaly.packetStorm => '⛈️',
        BossAnomaly.blackoutSector => '🌑',
        BossAnomaly.mirrorMatrix => '🪞',
      };

  String get desc => switch (this) {
        BossAnomaly.packetStorm => 'Re-encrypts a hidden safe tile every 10s',
        BossAnomaly.blackoutSector => 'Masks numbers >3 tiles from your last sweep',
        BossAnomaly.mirrorMatrix => 'Horizontally mirrors the grid (+2⚡ bonus)',
      };
}

enum ActiveTool { none, flag, patch, radar }

enum OverclockDirective {
  overchargeCapacitor,
  firewallBounty,
  emergencyRestore,
  deepScan,
  corruptedSensor,
  empOverdrive,
  quantumLink,
  kineticSiphon,
  aegisProtocol,
}

extension OverclockDirectiveInfo on OverclockDirective {
  String get title => switch (this) {
        OverclockDirective.overchargeCapacitor => 'Overcharge Capacitor',
        OverclockDirective.firewallBounty => 'Firewall Bounty',
        OverclockDirective.emergencyRestore => 'Emergency Restore',
        OverclockDirective.deepScan => 'Deep Scan',
        OverclockDirective.corruptedSensor => 'Corrupted Sensor',
        OverclockDirective.empOverdrive => 'EMP Overdrive',
        OverclockDirective.quantumLink => 'Quantum Link',
        OverclockDirective.kineticSiphon => 'Kinetic Siphon',
        OverclockDirective.aegisProtocol => 'Aegis Protocol',
      };

  String get icon => switch (this) {
        OverclockDirective.overchargeCapacitor => '⚡',
        OverclockDirective.firewallBounty => '🔒',
        OverclockDirective.emergencyRestore => '🛡️',
        OverclockDirective.deepScan => '📡',
        OverclockDirective.corruptedSensor => '⚠️',
        OverclockDirective.empOverdrive => '💥',
        OverclockDirective.quantumLink => '🔗',
        OverclockDirective.kineticSiphon => '⚙️',
        OverclockDirective.aegisProtocol => '💠',
      };

  String get upside => switch (this) {
        OverclockDirective.overchargeCapacitor => '+1⚡ every 4 safe tiles (instead of 5)',
        OverclockDirective.firewallBounty => '+1⚡ refunded per cracked firewall',
        OverclockDirective.emergencyRestore => 'Restore +1🛡️ Shield & gain +1⚡ now',
        OverclockDirective.deepScan => 'Free 3×3 Radar scan on first tap',
        OverclockDirective.corruptedSensor => 'Gain +3⚡ Energy immediately',
        OverclockDirective.empOverdrive => 'Auto-flags 1 Glitch on wave start',
        OverclockDirective.quantumLink => 'Warp Nodes also scan a 3×3 zone at exit',
        OverclockDirective.kineticSiphon => '10× Sweep Combo restores +1🛡️ Shield',
        OverclockDirective.aegisProtocol => 'Auto-Patch buffer absorbs 1 Glitch hit',
      };

  String get downside => switch (this) {
        OverclockDirective.overchargeCapacitor => 'Lose 1🛡️ Shield (min 1)',
        OverclockDirective.firewallBounty => '+3 extra 🔒 Encrypted Firewalls',
        OverclockDirective.emergencyRestore => '+2 extra 👾 Glitches this wave',
        OverclockDirective.deepScan => '+2 extra 🔒 Encrypted Firewalls',
        OverclockDirective.corruptedSensor => '1 numbered tile lies by ±1',
        OverclockDirective.empOverdrive => '+3 extra 👾 Glitches this wave',
        OverclockDirective.quantumLink => '+2 extra 🔒 Encrypted Firewalls',
        OverclockDirective.kineticSiphon => '+2 extra 👾 Glitches this wave',
        OverclockDirective.aegisProtocol => 'Start wave with -1⚡ Energy (min 0)',
      };
}
enum CyberTheme {
  systemDynamic,
  matrixPhosphor,
  synthwaveNeon,
  amberMainframe,
}

extension CyberThemeInfo on CyberTheme {
  String get title => switch (this) {
        CyberTheme.systemDynamic => 'System Dynamic',
        CyberTheme.matrixPhosphor => 'Matrix Phosphor',
        CyberTheme.synthwaveNeon => 'Synthwave Neon',
        CyberTheme.amberMainframe => 'Amber Mainframe',
      };

  String get icon => switch (this) {
        CyberTheme.systemDynamic => '🎨',
        CyberTheme.matrixPhosphor => '🟢',
        CyberTheme.synthwaveNeon => '🟣',
        CyberTheme.amberMainframe => '🟡',
      };

  int get requiredAchievements => switch (this) {
        CyberTheme.systemDynamic => 0,
        CyberTheme.matrixPhosphor => 1,
        CyberTheme.synthwaveNeon => 3,
        CyberTheme.amberMainframe => 5,
      };

  Color? get seedColor => switch (this) {
        CyberTheme.systemDynamic => null,
        CyberTheme.matrixPhosphor => const Color(0xFF00E676),
        CyberTheme.synthwaveNeon => const Color(0xFFFF2A85),
        CyberTheme.amberMainframe => const Color(0xFFFFB300),
      };
}

class TacticalAchievement {
  final String id;
  final String icon;
  final String title;
  final String desc;
  final int rewardShards;

  const TacticalAchievement({
    required this.id,
    required this.icon,
    required this.title,
    required this.desc,
    required this.rewardShards,
  });
}

const List<TacticalAchievement> kAchievements = [
  TacticalAchievement(
    id: 'first_boot',
    icon: '🛡️',
    title: 'First Boot',
    desc: 'Clear your first Sector',
    rewardShards: 15,
  ),
  TacticalAchievement(
    id: 'ghost_protocol',
    icon: '👻',
    title: 'Ghost Protocol',
    desc: 'Clear any Sector with 0 flags placed (No-Flag)',
    rewardShards: 30,
  ),
  TacticalAchievement(
    id: 'speed_demon',
    icon: '⚡',
    title: 'Speed Demon',
    desc: 'Reach 2.00+ 3BV/s on a Sector clear',
    rewardShards: 35,
  ),
  TacticalAchievement(
    id: 'blitz_runner',
    icon: '⏱️',
    title: 'Blitz Runner',
    desc: 'Chain 5+ board clears in a single Blitz run',
    rewardShards: 35,
  ),
  TacticalAchievement(
    id: 'boss_slayer',
    icon: '🏆',
    title: 'Boss Slayer',
    desc: 'Defeat an Overclock Wave 5 Boss Anomaly',
    rewardShards: 50,
  ),
  TacticalAchievement(
    id: 'cyber_veteran',
    icon: '🔥',
    title: 'Cyber Veteran',
    desc: 'Reach a 3-day Daily Challenge streak',
    rewardShards: 40,
  ),
];

class ByteSweeperApp extends StatefulWidget {
  final ColorScheme initialLight;
  final ColorScheme initialDark;

  const ByteSweeperApp({
    super.key,
    required this.initialLight,
    required this.initialDark,
  });

  @override
  State<ByteSweeperApp> createState() => _ByteSweeperAppState();
}

class _ByteSweeperAppState extends State<ByteSweeperApp>
    with WidgetsBindingObserver {
  late ColorScheme _lightScheme;
  late ColorScheme _darkScheme;
  CyberTheme _activeTheme = CyberTheme.systemDynamic;

  void _setTheme(CyberTheme theme) {
    setState(() => _activeTheme = theme);
  }

  @override
  void initState() {
    super.initState();
    _lightScheme = widget.initialLight;
    _darkScheme = widget.initialDark;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshSystemColors();
    }
  }

  Future<void> _refreshSystemColors() async {
    final schemes = await _loadSystemSchemes();
    if (!mounted) return;
    setState(() {
      _lightScheme = schemes.$1;
      _darkScheme = schemes.$2;
    });
  }

  @override
  Widget build(BuildContext context) {
    final seed = _activeTheme.seedColor;
    final effectiveLight = seed == null
        ? _lightScheme
        : ColorScheme.fromSeed(seedColor: seed, brightness: Brightness.light);
    final effectiveDark = seed == null
        ? _darkScheme
        : ColorScheme.fromSeed(seedColor: seed, brightness: Brightness.dark);

    return MaterialApp(
      title: 'ByteSweeper',
      debugShowCheckedModeBanner: false,
      themeMode: seed == null ? ThemeMode.system : ThemeMode.dark,
      theme: ThemeData(
        colorScheme: effectiveLight,
        useMaterial3: true,
        pageTransitionsTheme: const PageTransitionsTheme(
          builders: {
            TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
          },
        ),
      ),
      darkTheme: ThemeData(
        colorScheme: effectiveDark,
        useMaterial3: true,
        pageTransitionsTheme: const PageTransitionsTheme(
          builders: {
            TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
          },
        ),
      ),
      home: ByteSweeperScreen(
        activeTheme: _activeTheme,
        onThemeChanged: _setTheme,
      ),
    );
  }
}

/// Fast 180ms hold gesture detector for crisp one-handed flagging/sweeping.
class _QuickTileGesture extends StatefulWidget {
  final VoidCallback onTap;
  final VoidCallback onQuickHold;
  final VoidCallback? onPressStart;
  final VoidCallback? onPressEnd;
  final Widget child;

  const _QuickTileGesture({
    required this.onTap,
    required this.onQuickHold,
    this.onPressStart,
    this.onPressEnd,
    required this.child,
  });

  @override
  State<_QuickTileGesture> createState() => _QuickTileGestureState();
}

class _QuickTileGestureState extends State<_QuickTileGesture> {
  Timer? _holdTimer;
  bool _holdTriggered = false;
  bool _pointerActive = false;

  void _cancelTimer() {
    _holdTimer?.cancel();
    _holdTimer = null;
  }

  @override
  void dispose() {
    _cancelTimer();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) {
        _pointerActive = true;
        _holdTriggered = false;
        widget.onPressStart?.call();
        _cancelTimer();
        _holdTimer = Timer(const Duration(milliseconds: 180), () {
          if (_pointerActive) {
            _holdTriggered = true;
            widget.onQuickHold();
          }
        });
      },
      onPointerUp: (_) {
        _cancelTimer();
        widget.onPressEnd?.call();
        if (_pointerActive && !_holdTriggered) {
          widget.onTap();
        }
        _pointerActive = false;
      },
      onPointerCancel: (_) {
        _cancelTimer();
        widget.onPressEnd?.call();
        _pointerActive = false;
      },
      child: widget.child,
    );
  }
}

class ByteSweeperScreen extends StatefulWidget {
  final CyberTheme activeTheme;
  final ValueChanged<CyberTheme> onThemeChanged;

  const ByteSweeperScreen({
    super.key,
    required this.activeTheme,
    required this.onThemeChanged,
  });

  @override
  State<ByteSweeperScreen> createState() => _ByteSweeperScreenState();
}

class _ByteSweeperScreenState extends State<ByteSweeperScreen>
    with TickerProviderStateMixin {
  final ArcadeAudio _audio = ArcadeAudio();
  Random _rng = Random();
  late final AnimationController _hitController;
  late final AnimationController _winController;
  late final AnimationController _warpController;
  late final AnimationController _empController;
  late final AnimationController _radarController;
  (int, int)? _radarCenter;

  int _levelIdx = 1;
  bool _isDailyMode = false;
  bool _isBlitzMode = false;
  int _blitzBoardsCleared = 0;
  int _bestBlitzBoards = 0;
  LevelConfig? _customConfig;
  int _boardSeed = 0;

  int _maxUnlockedLevel = 1;
  int _overclockWave = 1;
  int _bestOverclockWave = 0;
  OverclockDirective? _activeDirective;
  BossAnomaly? _activeBoss;
  (int, int)? _lastSweptPos;
  int _comboCount = 0;
  DateTime? _lastSafeRevealAt;
  bool _aegisBufferActive = false;
  int _runPeakCombo = 0;
  int _runTilesSwept = 0;
  double _runBest3bvSec = 0.0;
  final List<OverclockDirective> _runDirectivesDrafted = [];
  final Map<int, int> _bestTimes = {};

  // Daily Challenge state
  int _dailyStreak = 0;
  String _lastDailyWinDate = '';
  String _dailyBestDate = '';
  int? _dailyBestTime;

  // Lifetime Career Stats
  int _statGamesPlayed = 0;
  int _statSectorsCleared = 0;
  int _statGlitchesPatched = 0;
  int _statEmpFired = 0;
  int _statFirewallsCracked = 0;
  int _statWarpsTaken = 0;

  /// When true, primary tap places a flag and 180ms hold sweeps.
  bool _flagFirstMode = false;

  int _rows = 6;
  int _cols = 6;
  int _numGlitches = 5;
  int _numEncrypted = 0;
  int _shields = 3;
  int _energy = 2;
  final ValueNotifier<int> _elapsedSeconds = ValueNotifier<int>(0);
  Set<(int, int)> _highlightedNeighbors = const {};
  Timer? _timer;

  ActiveTool _activeTool = ActiveTool.none;
  bool _firstClick = true;
  bool _gameOver = false;
  bool _levelCleared = false;
  String _statusFeed = 'Ready to sweep! Tap any tile to begin.';
  List<List<Tile>> _tiles = [];

  @override
  void initState() {
    super.initState();
    _hitController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    _winController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    );
    _warpController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
    _empController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 580),
    );
    _radarController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 620),
    );
    _loadLevel(1);
    _loadProgress();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _elapsedSeconds.dispose();
    _audio.dispose();
    _hitController.dispose();
    _winController.dispose();
    _warpController.dispose();
    _empController.dispose();
    _radarController.dispose();
    super.dispose();
  }

  String _dateKey(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y$m$d';
  }

  String get _todayKey => _dateKey(DateTime.now());
  String get _yesterdayKey =>
      _dateKey(DateTime.now().subtract(const Duration(days: 1)));

  int get _todaySeed => int.parse(_todayKey);

  bool get _isTodayDailyCleared => _lastDailyWinDate == _todayKey;

  LevelConfig get _activeConfig {
    if (_customConfig != null) return _customConfig!;
    if (_isBlitzMode) return kBlitzLevel;
    if (_isDailyMode) return kDailyLevel;
    return kLevels[_levelIdx];
  }

  (int, int)? get _tutorialHintTile {
    if (!_activeConfig.isTutorial || _gameOver) return null;
    if (_firstClick || !_tiles[2][2].revealed) return (2, 2);
    if (!_tiles[0][0].flagged && !_tiles[0][0].revealed) return (0, 0);
    if (!_tiles[1][3].revealed) return (1, 3);
    if (!_tiles[2][1].revealed) return (2, 1);
    return null;
  }

  void _updateTutorialCoach() {
    if (!_activeConfig.isTutorial || _gameOver) return;
    if (!_tiles[0][0].flagged && !_tiles[0][0].revealed) {
      _statusFeed =
          'Tutorial 2/4: Hold tile (1, 1) (or tap 🚩 Flag) to mark the Glitch.';
    } else if (_tiles[1][3].encryptionLayers > 0) {
      _statusFeed =
          'Tutorial 3/4: Tap 🔒 at (2, 4) twice—once to crack, once to decrypt.';
    } else if (!_tiles[1][3].revealed) {
      _statusFeed =
          'Tutorial 3/4: Firewall cracked! Tap (2, 4) again to reveal it.';
    } else if (!_tiles[2][1].revealed) {
      _statusFeed =
          'Tutorial 4/4: Tap Warp Node ⇄ at (3, 2) or test Radar/Patch (⚡), then clear the rest!';
    }
  }

  /// Encodes current board dimensions + seed into a shareable code like "10-8K49M2".
  String get _shareCode {
    final seedCode = _boardSeed.toRadixString(36).toUpperCase().padLeft(6, '0');
    return '$_rows-$seedCode';
  }

  int _statNoFlagWins = 0;
  double _best3bvPerSec = 0.0;
  int _last3bv = 0;
  double _last3bvPerSec = 0.0;
  bool _placedAnyFlagThisGame = false;
  List<String> _recentSeeds = [];
  bool _showWinBurst = false;

  // v2.3.0 Achievements & Themes
  Set<String> _unlockedAchievements = {};

  // v2.0.0 Kernel Upgrades & Data Shards
  int _dataShards = 0;
  int _upgCapacitor = 0; // 0..3: +1 starting energy per tier
  int _upgHull = 0;      // 0..3: +1 max shield at T1, 15/25/35% deflect chance
  int _upgSubroutine = 0; // 0..3: T1 Radar 2⚡, T2 EMP 3⚡, T3 +1⚡ on NF clear
  int _upgReroll = 0;    // 0..3: 1..3 Directive rerolls per Overclock run
  int _runRerollsLeft = 0;

  int get _maxShields => _upgHull >= 1 ? 4 : 3;
  int get _radarCost => _upgSubroutine >= 1 ? 2 : 3;
  int get _empCost => _upgSubroutine >= 2 ? 3 : 4;
  double get _hullDeflectChance => switch (_upgHull) {
        1 => 0.15,
        2 => 0.25,
        3 => 0.35,
        _ => 0.0,
      };

  SharedPreferences? _prefs;

  Future<SharedPreferences> _getPrefs() async =>
      _prefs ??= await SharedPreferences.getInstance();

  Future<void> _loadProgress() async {
    final prefs = await _getPrefs();
    if (!mounted) return;
    setState(() {
      _dataShards = prefs.getInt('data_shards') ?? 0;
      _unlockedAchievements =
          (prefs.getStringList('unlocked_achievements') ?? []).toSet();
      final savedThemeIdx = (prefs.getInt('cyber_theme') ?? 0)
          .clamp(0, CyberTheme.values.length - 1);
      final restoredTheme = CyberTheme.values[savedThemeIdx];
      if (_unlockedAchievements.length >= restoredTheme.requiredAchievements) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onThemeChanged(restoredTheme);
        });
      }
      _upgCapacitor = (prefs.getInt('upg_capacitor') ?? 0).clamp(0, 3);
      _upgHull = (prefs.getInt('upg_hull') ?? 0).clamp(0, 3);
      _upgSubroutine = (prefs.getInt('upg_subroutine') ?? 0).clamp(0, 3);
      _upgReroll = (prefs.getInt('upg_reroll') ?? 0).clamp(0, 3);
      _statNoFlagWins = prefs.getInt('stat_nf_wins') ?? 0;
      _best3bvPerSec = prefs.getDouble('best_3bv_sec') ?? 0.0;
      _recentSeeds = prefs.getStringList('recent_seeds') ?? [];
      _maxUnlockedLevel =
          (prefs.getInt('max_unlocked_level') ?? 1).clamp(1, kLevels.length - 1);
      _bestOverclockWave = prefs.getInt('best_overclock_wave') ?? 0;
      _bestBlitzBoards = prefs.getInt('best_blitz_boards') ?? 0;
      _flagFirstMode = prefs.getBool('flag_first_mode') ?? false;

      _dailyStreak = prefs.getInt('daily_streak') ?? 0;
      _lastDailyWinDate = prefs.getString('last_daily_win_date') ?? '';
      if (_lastDailyWinDate.isNotEmpty &&
          _lastDailyWinDate != _todayKey &&
          _lastDailyWinDate != _yesterdayKey) {
        _dailyStreak = 0;
      }
      _dailyBestDate = prefs.getString('daily_best_date') ?? '';
      if (_dailyBestDate == _todayKey) {
        _dailyBestTime = prefs.getInt('daily_best_time');
      } else {
        _dailyBestTime = null;
      }

      _statGamesPlayed = prefs.getInt('stat_games_played') ?? 0;
      _statSectorsCleared = prefs.getInt('stat_sectors_cleared') ?? 0;
      _statGlitchesPatched = prefs.getInt('stat_glitches_patched') ?? 0;
      _statEmpFired = prefs.getInt('stat_emp_fired') ?? 0;
      _statFirewallsCracked = prefs.getInt('stat_firewalls_cracked') ?? 0;
      _statWarpsTaken = prefs.getInt('stat_warps_taken') ?? 0;

      for (int i = 0; i < kLevels.length - 1; i++) {
        final t = prefs.getInt('best_time_$i');
        if (t != null) _bestTimes[i] = t;
      }
      if (_maxUnlockedLevel > 1) {
        _loadLevel(_maxUnlockedLevel);
      }
    });
  }

  Future<void> _saveProgress() async {
    final prefs = await _getPrefs();
    await prefs.setInt('max_unlocked_level', _maxUnlockedLevel);
    await prefs.setInt('data_shards', _dataShards);
    await prefs.setStringList(
        'unlocked_achievements', _unlockedAchievements.toList());
    await prefs.setInt('cyber_theme', widget.activeTheme.index);
    await prefs.setInt('upg_capacitor', _upgCapacitor);
    await prefs.setInt('upg_hull', _upgHull);
    await prefs.setInt('upg_subroutine', _upgSubroutine);
    await prefs.setInt('upg_reroll', _upgReroll);
    await prefs.setInt('stat_nf_wins', _statNoFlagWins);
    await prefs.setDouble('best_3bv_sec', _best3bvPerSec);
    await prefs.setStringList('recent_seeds', _recentSeeds);
    await prefs.setInt('best_overclock_wave', _bestOverclockWave);
    await prefs.setInt('best_blitz_boards', _bestBlitzBoards);
    await prefs.setBool('flag_first_mode', _flagFirstMode);
    await prefs.setInt('daily_streak', _dailyStreak);
    await prefs.setString('last_daily_win_date', _lastDailyWinDate);
    if (_dailyBestTime != null) {
      await prefs.setString('daily_best_date', _todayKey);
      await prefs.setInt('daily_best_time', _dailyBestTime!);
    }

    await prefs.setInt('stat_games_played', _statGamesPlayed);
    await prefs.setInt('stat_sectors_cleared', _statSectorsCleared);
    await prefs.setInt('stat_glitches_patched', _statGlitchesPatched);
    await prefs.setInt('stat_emp_fired', _statEmpFired);
    await prefs.setInt('stat_firewalls_cracked', _statFirewallsCracked);
    await prefs.setInt('stat_warps_taken', _statWarpsTaken);

    for (final entry in _bestTimes.entries) {
      await prefs.setInt('best_time_${entry.key}', entry.value);
    }
  }

  void _toggleFlagFirstMode() {
    HapticFeedback.selectionClick();
    setState(() {
      _flagFirstMode = !_flagFirstMode;
      _statusFeed = _flagFirstMode
          ? 'One-Handed Flag-First ON: Tap to Flag • Hold (180ms) to Sweep.'
          : 'Sweep-First Mode ON: Tap to Sweep • Hold (180ms) to Flag.';
    });
    _saveProgress();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _gameOver) return;
      if (_isBlitzMode) {
        if (_elapsedSeconds.value <= 1) {
          _elapsedSeconds.value = 0;
          setState(() => _endGame(won: false));
          return;
        }
        _elapsedSeconds.value--;
        return;
      }
      _elapsedSeconds.value++;
      if (_activeBoss == BossAnomaly.packetStorm &&
          !_firstClick &&
          _elapsedSeconds.value % 10 == 0) {
        final candidates = _tiles
            .expand((row) => row)
            .where((t) =>
                !t.revealed &&
                !t.flagged &&
                !t.isGlitch &&
                t.encryptionLayers == 0)
            .toList();
        if (candidates.isNotEmpty) {
          final target = candidates[_rng.nextInt(candidates.length)];
          setState(() {
            target.encryptionLayers = 2;
            _statusFeed =
                '⛈️ Packet Storm encrypted (${target.r + 1}, ${target.c + 1})!';
          });
        }
      }
    });
  }

  void _stopTimer() {
    _timer?.cancel();
  }

  void _triggerHitAnimation() => _hitController.forward(from: 0.0);
  void _triggerWarpAnimation() => _warpController.forward(from: 0.0);
  void _triggerWinCascade() => _winController.forward(from: 0.0);
  void _triggerEmpAnimation() => _empController.forward(from: 0.0);
  void _triggerRadarAnimation(int r, int c) {
    _radarCenter = (r, c);
    _radarController.forward(from: 0.0);
  }

  void _loadBlitzMode({bool keepChain = false}) {
    _stopTimer();
    _isBlitzMode = true;
    _isDailyMode = false;
    _customConfig = null;
    if (!keepChain) {
      _blitzBoardsCleared = 0;
    }
    _boardSeed = Random().nextInt(2176782336);
    _rng = Random(_boardSeed);
    _hitController.reset();
    _winController.reset();
    _warpController.reset();
    _empController.reset();
    _radarController.reset();
    _radarCenter = null;

    final scaledGlitches = (10 + (_blitzBoardsCleared ~/ 2)).clamp(10, 18);
    final scaledEncrypted = _blitzBoardsCleared >= 2 ? 2 : 0;

    setState(() {
      _rows = kBlitzLevel.rows;
      _cols = kBlitzLevel.cols;
      _numGlitches = scaledGlitches;
      _numEncrypted = scaledEncrypted;
      _shields = _maxShields;
      if (!keepChain) {
        _energy = 2 + _upgCapacitor;
        _elapsedSeconds.value = 45;
      }
      _highlightedNeighbors = const {};
      _activeTool = ActiveTool.none;
      _firstClick = true;
      _gameOver = false;
      _levelCleared = false;
      _placedAnyFlagThisGame = false;
      _showWinBurst = false;
      _tiles = List.generate(
        _rows,
        (r) => List.generate(_cols, (c) => Tile(r, c)),
      );
      _statusFeed = keepChain
          ? '⚡ +12s! Blitz Board ${_blitzBoardsCleared + 1} ($scaledGlitches Glitches) — Keep sweeping!'
          : '⏱️ Blitz Mode: 45s on the clock! Clear boards (+12s) • Glitches cost -8s.';
    });
  }

  void _loadDailyChallenge() {
    _stopTimer();
    _isBlitzMode = false;
    _isDailyMode = true;
    _customConfig = null;
    _boardSeed = _todaySeed;
    _rng = Random(_boardSeed);
    _hitController.reset();
    _winController.reset();
    _warpController.reset();
    _empController.reset();
    _radarController.reset();
    _radarCenter = null;

    setState(() {
      _rows = kDailyLevel.rows;
      _cols = kDailyLevel.cols;
      _numGlitches = kDailyLevel.glitches;
      _numEncrypted = kDailyLevel.encryptedTiles;
      _shields = 3;
      _energy = 2;
      _elapsedSeconds.value = 0;
      _highlightedNeighbors = const {};
      _activeTool = ActiveTool.none;
      _firstClick = true;
      _gameOver = false;
      _levelCleared = false;
      _placedAnyFlagThisGame = false;
      _showWinBurst = false;
      _tiles = List.generate(
        _rows,
        (r) => List.generate(_cols, (c) => Tile(r, c)),
      );
      _statusFeed =
          'Daily #$_todayKey — $_numGlitches Glitches, $_numEncrypted Encrypted Tiles.';
    });
  }

  void _loadCustomSeed({required int gridSize, required int seed}) {
    _stopTimer();
    _isBlitzMode = false;
    _isDailyMode = false;
    _boardSeed = seed.abs() % 2176782336; // fits cleanly in 6 base36 chars
    _rng = Random(_boardSeed);

    final glitches = switch (gridSize) {
      8 => 10,
      12 => 26,
      _ => 18,
    };
    final encrypted = switch (gridSize) {
      8 => 2,
      12 => 7,
      _ => 4,
    };

    final seedLabel =
        _boardSeed.toRadixString(36).toUpperCase().padLeft(6, '0');
    _customConfig = LevelConfig(
      name: 'Seed $gridSize-$seedLabel',
      rows: gridSize,
      cols: gridSize,
      glitches: glitches,
      encryptedTiles: encrypted,
      isCustom: true,
    );

    _hitController.reset();
    _winController.reset();
    _warpController.reset();
    _empController.reset();
    _radarController.reset();
    _radarCenter = null;

    setState(() {
      _rows = gridSize;
      _cols = gridSize;
      _numGlitches = glitches;
      _numEncrypted = encrypted;
      _shields = 3;
      _energy = 2;
      _elapsedSeconds.value = 0;
      _highlightedNeighbors = const {};
      _activeTool = ActiveTool.none;
      _firstClick = true;
      _gameOver = false;
      _levelCleared = false;
      _placedAnyFlagThisGame = false;
      _showWinBurst = false;
      _tiles = List.generate(
        _rows,
        (r) => List.generate(_cols, (c) => Tile(r, c)),
      );
      _statusFeed =
          'Loaded Seed $gridSize-$seedLabel — $_numGlitches Glitches, $_numEncrypted 🔒.';
    });
  }

  void _loadLevel(int idx, {bool keepOverclockRun = false}) {
    _stopTimer();
    _isBlitzMode = false;
    _isDailyMode = false;
    _customConfig = null;
    _boardSeed = Random().nextInt(2176782336);
    _rng = Random(_boardSeed);
    _levelIdx = idx.clamp(0, kLevels.length - 1);
    final cfg = kLevels[_levelIdx];
    _hitController.reset();
    _winController.reset();
    _warpController.reset();
    _empController.reset();
    _radarController.reset();
    _radarCenter = null;

    if (!keepOverclockRun) {
      _overclockWave = 1;
      _activeDirective = null;
      _runPeakCombo = 0;
      _runTilesSwept = 0;
      _runBest3bvSec = 0.0;
      _runDirectivesDrafted.clear();
      _runRerollsLeft = _upgReroll;
    }

    _comboCount = 0;
    _lastSafeRevealAt = null;
    _aegisBufferActive = false;
    _lastSweptPos = null;
    _activeBoss = null;

    if (cfg.isOverclock && _overclockWave % 5 == 0) {
      final bosses = BossAnomaly.values;
      _activeBoss = bosses[(_overclockWave ~/ 5 - 1) % bosses.length];
      if (_activeBoss == BossAnomaly.mirrorMatrix) {
        _energy += 2;
      }
    }

    int extraGlitches = 0;
    int extraEncrypted = 0;
    if (cfg.isOverclock && keepOverclockRun && _activeDirective != null) {
      _runDirectivesDrafted.add(_activeDirective!);
      switch (_activeDirective!) {
        case OverclockDirective.overchargeCapacitor:
          _shields = max(1, _shields - 1);
        case OverclockDirective.firewallBounty:
          extraEncrypted += 3;
        case OverclockDirective.emergencyRestore:
          _shields = min(_maxShields, _shields + 1);
          _energy += 1;
          extraGlitches += 2;
        case OverclockDirective.deepScan:
          extraEncrypted += 2;
        case OverclockDirective.corruptedSensor:
          _energy += 3;
        case OverclockDirective.empOverdrive:
          extraGlitches += 3;
        case OverclockDirective.quantumLink:
          extraEncrypted += 2;
        case OverclockDirective.kineticSiphon:
          extraGlitches += 2;
        case OverclockDirective.aegisProtocol:
          _aegisBufferActive = true;
          _energy = max(0, _energy - 1);
      }
    }

    final glitchCount = cfg.isOverclock
        ? (cfg.glitches + (_overclockWave - 1) * 3 + extraGlitches).clamp(28, 56)
        : cfg.glitches;
    final encryptedCount = cfg.isOverclock
        ? (cfg.encryptedTiles + (_overclockWave - 1) + extraEncrypted).clamp(8, 20)
        : cfg.encryptedTiles;

    setState(() {
      _rows = cfg.rows;
      _cols = cfg.cols;
      _numGlitches = glitchCount;
      _numEncrypted = encryptedCount;
      if (!keepOverclockRun) {
        _shields = _maxShields;
        _energy = (cfg.isTutorial ? 4 : 2) + _upgCapacitor;
      }
      _elapsedSeconds.value = 0;
      _highlightedNeighbors = const {};
      _activeTool = ActiveTool.none;
      _firstClick = true;
      _gameOver = false;
      _levelCleared = false;
      _placedAnyFlagThisGame = false;
      _showWinBurst = false;
      _tiles = List.generate(
        _rows,
        (r) => List.generate(_cols, (c) => Tile(r, c)),
      );
      _statusFeed = cfg.isTutorial
          ? 'Tutorial 1/4: Tap the highlighted tile (3, 3) to sweep a safe zone.'
          : (cfg.isOverclock
              ? (_activeBoss != null
                  ? '⚠️ BOSS WAVE $_overclockWave [${_activeBoss!.icon} ${_activeBoss!.title}]: ${_activeBoss!.desc}'
                  : 'Overclock Wave $_overclockWave — $_numGlitches Glitches, $_numEncrypted 🔒.')
              : (_numEncrypted > 0
                  ? 'Loaded ${cfg.name} — $_numGlitches Glitches, $_numEncrypted 🔒.'
                  : 'Loaded ${cfg.name} — $_numGlitches Glitches detected.'));
    });
  }

  void _retryCurrentBoard() {
    HapticFeedback.selectionClick();
    if (_customConfig != null) {
      _loadCustomSeed(gridSize: _rows, seed: _boardSeed);
    } else if (_isBlitzMode) {
      _loadBlitzMode();
    } else if (_isDailyMode) {
      _loadDailyChallenge();
    } else {
      _loadLevel(_levelIdx);
    }
  }

  void _advanceLevel() {
    if (_customConfig != null) {
      _loadCustomSeed(
        gridSize: _rows,
        seed: Random().nextInt(2176782336),
      );
      return;
    }
    if (_isBlitzMode) {
      _loadBlitzMode();
      return;
    }
    if (_isDailyMode) {
      _loadLevel(_maxUnlockedLevel);
      return;
    }
    final cfg = kLevels[_levelIdx];
    if (cfg.isOverclock) {
      _showDirectivePicker();
    } else if (_levelIdx + 1 < kLevels.length) {
      _loadLevel(_levelIdx + 1);
    } else {
      _loadLevel(1);
    }
  }

  int get _remainingGlitches {
    int activeGlitches = 0;
    int placedFlags = 0;
    for (final row in _tiles) {
      for (final t in row) {
        if (t.isGlitch) activeGlitches++;
        if (t.flagged && !t.revealed) placedFlags++;
      }
    }
    final total = _firstClick ? _numGlitches : activeGlitches;
    return max(0, total - placedFlags);
  }

  Iterable<(int, int)> _neighbors(int r, int c) sync* {
    for (int dr = -1; dr <= 1; dr++) {
      for (int dc = -1; dc <= 1; dc++) {
        if (dr == 0 && dc == 0) continue;
        final nr = r + dr;
        final nc = c + dc;
        if (nr >= 0 && nr < _rows && nc >= 0 && nc < _cols) {
          yield (nr, nc);
        }
      }
    }
  }

  bool _isBoardSolvable(int startR, int startC) {
    final simRevealed = List.generate(_rows, (_) => List.filled(_cols, false));
    final simFlagged = List.generate(_rows, (_) => List.filled(_cols, false));
    int safeToReveal = _rows * _cols - _numGlitches;
    int revealedCount = 0;

    void simReveal(int r, int c) {
      final stack = <(int, int)>[(r, c)];
      while (stack.isNotEmpty) {
        final (cr, cc) = stack.removeLast();
        if (simRevealed[cr][cc] || simFlagged[cr][cc]) continue;
        final t = _tiles[cr][cc];
        if (t.isGlitch) return;
        simRevealed[cr][cc] = true;
        revealedCount++;
        if (t.warpTarget != null) {
          stack.add(t.warpTarget!);
        }
        if (t.adjacentGlitches == 0) {
          for (final n in _neighbors(cr, cc)) {
            if (!simRevealed[n.$1][n.$2] && !simFlagged[n.$1][n.$2]) {
              stack.add(n);
            }
          }
        }
      }
    }

    simReveal(startR, startC);

    bool progress = true;
    while (progress && revealedCount < safeToReveal) {
      progress = false;

      // Build frontier constraints: (unrevealedCellsSet, remainingGlitches)
      final constraints = <(Set<(int, int)>, int)>[];

      for (int r = 0; r < _rows; r++) {
        for (int c = 0; c < _cols; c++) {
          if (!simRevealed[r][c]) continue;
          final clue = _tiles[r][c].adjacentGlitches;
          if (clue == 0) continue;

          int flags = 0;
          final unknown = <(int, int)>{};
          for (final (nr, nc) in _neighbors(r, c)) {
            if (simFlagged[nr][nc]) {
              flags++;
            } else if (!simRevealed[nr][nc]) {
              unknown.add((nr, nc));
            }
          }
          if (unknown.isEmpty) continue;

          final rem = clue - flags;
          if (rem == 0) {
            for (final (ur, uc) in unknown) {
              simReveal(ur, uc);
            }
            progress = true;
          } else if (rem == unknown.length) {
            for (final (ur, uc) in unknown) {
              simFlagged[ur][uc] = true;
            }
            progress = true;
          } else {
            constraints.add((unknown, rem));
          }
        }
      }

      if (progress) continue;

      // Subset difference deduction (e.g. overlapping 1 and 2 clues)
      for (int i = 0; i < constraints.length && !progress; i++) {
        final (setA, remA) = constraints[i];
        for (int j = 0; j < constraints.length && !progress; j++) {
          if (i == j) continue;
          final (setB, remB) = constraints[j];
          if (setA.length < setB.length && setB.containsAll(setA)) {
            final diff = setB.difference(setA);
            final diffRem = remB - remA;
            if (diffRem == 0) {
              for (final (ur, uc) in diff) {
                simReveal(ur, uc);
              }
              progress = true;
            } else if (diffRem == diff.length) {
              for (final (ur, uc) in diff) {
                simFlagged[ur][uc] = true;
              }
              progress = true;
            }
          }
        }
      }
    }

    return revealedCount == safeToReveal;
  }

  void _populateBoard(int safeR, int safeC) {
    if (_activeConfig.isTutorial) {
      const tutorialGlitches = [(0, 0), (0, 5), (5, 0), (3, 5)];
      for (final (gr, gc) in tutorialGlitches) {
        _tiles[gr][gc].isGlitch = true;
      }
      for (int r = 0; r < _rows; r++) {
        for (int c = 0; c < _cols; c++) {
          if (!_tiles[r][c].isGlitch) {
            _tiles[r][c].adjacentGlitches = _neighbors(r, c)
                .where((pos) => _tiles[pos.$1][pos.$2].isGlitch)
                .length;
          }
        }
      }
      _tiles[1][3].encryptionLayers = 2; // 2-tap firewall
      _tiles[2][1].warpTarget = (4, 4); // Warp node pair
      _tiles[4][4].warpTarget = (2, 1);
      return;
    }

    final useNoGuess = !(_activeConfig.isOverclock &&
        _activeDirective == OverclockDirective.corruptedSensor);
    final maxAttempts = useNoGuess ? 40 : 1;

    for (int attempt = 0; attempt < maxAttempts; attempt++) {
      for (int r = 0; r < _rows; r++) {
        for (int c = 0; c < _cols; c++) {
          final t = _tiles[r][c];
          t.isGlitch = false;
          t.adjacentGlitches = 0;
          t.encryptionLayers = 0;
          t.warpTarget = null;
          t.isLiarTile = false;
        }
      }
      _generateCandidateLayout(safeR, safeC, attempt);
      if (!useNoGuess || _isBoardSolvable(safeR, safeC)) {
        break;
      }
    }
  }

  void _generateCandidateLayout(int safeR, int safeC, int attempt) {
    final rng = Random(_boardSeed + safeR * 31 + safeC + attempt * 997);

    final forbidden = <(int, int)>{};
    for (int r = safeR - 1; r <= safeR + 1; r++) {
      for (int c = safeC - 1; c <= safeC + 1; c++) {
        if (r >= 0 && r < _rows && c >= 0 && c < _cols) {
          forbidden.add((r, c));
        }
      }
    }

    final candidates = <(int, int)>[];
    for (int r = 0; r < _rows; r++) {
      for (int c = 0; c < _cols; c++) {
        if (!forbidden.contains((r, c))) {
          candidates.add((r, c));
        }
      }
    }

    candidates.shuffle(rng);
    for (final (r, c) in candidates.take(_numGlitches)) {
      _tiles[r][c].isGlitch = true;
    }

    for (int r = 0; r < _rows; r++) {
      for (int c = 0; c < _cols; c++) {
        if (!_tiles[r][c].isGlitch) {
          _tiles[r][c].adjacentGlitches = _neighbors(r, c)
              .where((pos) => _tiles[pos.$1][pos.$2].isGlitch)
              .length;
        }
      }
    }

    final safeTiles = <(int, int)>[];
    for (int r = 0; r < _rows; r++) {
      for (int c = 0; c < _cols; c++) {
        if (!_tiles[r][c].isGlitch && !forbidden.contains((r, c))) {
          safeTiles.add((r, c));
        }
      }
    }
    safeTiles.shuffle(rng);

    int cursor = 0;
    if (safeTiles.length >= 2) {
      final a = safeTiles[0];
      final b = safeTiles[1];
      _tiles[a.$1][a.$2].warpTarget = b;
      _tiles[b.$1][b.$2].warpTarget = a;
      cursor = 2;
    }

    if (_numEncrypted > 0 && safeTiles.length > cursor) {
      for (final (er, ec) in safeTiles.skip(cursor).take(_numEncrypted)) {
        _tiles[er][ec].encryptionLayers = 2;
      }
    }

    if (_activeConfig.isOverclock && _activeDirective != null) {
      switch (_activeDirective!) {
        case OverclockDirective.corruptedSensor:
          final numbered = _tiles
              .expand((row) => row)
              .where((t) => !t.isGlitch && t.adjacentGlitches > 0 && !forbidden.contains((t.r, t.c)))
              .toList();
          if (numbered.isNotEmpty) {
            final liar = numbered[rng.nextInt(numbered.length)];
            liar.isLiarTile = true;
            if (liar.adjacentGlitches == 1) {
              liar.adjacentGlitches = 2;
            } else {
              liar.adjacentGlitches += rng.nextBool() ? 1 : -1;
            }
          }
        case OverclockDirective.deepScan:
          final centerR = _rows ~/ 2;
          final centerC = _cols ~/ 2;
          for (final (sr, sc) in [(centerR, centerC), ..._neighbors(centerR, centerC)]) {
            final st = _tiles[sr][sc];
            if (!st.revealed) {
              st.scanned = true;
              if (st.isGlitch) st.scannedGlitch = true;
            }
          }
        case OverclockDirective.empOverdrive:
          final glitches = _tiles
              .expand((row) => row)
              .where((t) => t.isGlitch && !t.flagged)
              .toList();
          if (glitches.isNotEmpty) {
            final target = glitches[rng.nextInt(glitches.length)];
            target.flagged = true;
            target.scanned = true;
            target.scannedGlitch = true;
            target.empLocked = true;
          }
        default:
          break;
      }
    }
  }

  void _toggleTool(ActiveTool tool) {
    setState(() {
      if (_activeTool == tool) {
        _activeTool = ActiveTool.none;
        return;
      }
      if (tool == ActiveTool.patch && _energy < 2) {
        _audio.play('error');
        _statusFeed = 'Need 2⚡ Energy to use Patch Tile.';
        return;
      }
      if (tool == ActiveTool.radar && _energy < 3) {
        _audio.play('error');
        _statusFeed = 'Need 3⚡ Energy to use Radar Scan.';
        return;
      }

      _activeTool = tool;
      switch (tool) {
        case ActiveTool.flag:
          _statusFeed = 'Flag Mode active: tap any hidden tile to toggle 🚩.';
        case ActiveTool.patch:
          _statusFeed = 'Patch active: tap any hidden tile to safely clear it.';
        case ActiveTool.radar:
          _statusFeed = 'Radar active: tap a center tile to scan a 3×3 area.';
        case ActiveTool.none:
          break;
      }
    });
  }

  void _triggerEmpPulse() {
    if (_gameOver) return;
    if (_firstClick) {
      _audio.play('error');
      setState(() => _statusFeed = 'Sweep your first tile before firing EMP.');
      return;
    }
    if (_energy < 4) {
      _audio.play('error');
      setState(() => _statusFeed = 'Need 4⚡ Energy to fire EMP Pulse.');
      return;
    }

    final unflaggedGlitches = <Tile>[];
    for (final row in _tiles) {
      for (final t in row) {
        if (t.isGlitch && !t.revealed && !t.flagged) {
          unflaggedGlitches.add(t);
        }
      }
    }

    if (unflaggedGlitches.isEmpty) {
      _audio.play('error');
      setState(() {
        _statusFeed = 'All active Glitches are already flagged or exposed!';
      });
      return;
    }

    final target = unflaggedGlitches[_rng.nextInt(unflaggedGlitches.length)];
    HapticFeedback.heavyImpact();
    _audio.play('emp');

    setState(() {
      _energy -= _empCost;
      _statEmpFired++;
      _activeTool = ActiveTool.none;
      target.flagged = true;
      target.scanned = true;
      target.scannedGlitch = true;
      target.empLocked = true;
      _statusFeed =
          'EMP Pulse locked & flagged Glitch at (${target.r + 1}, ${target.c + 1})!';
    });
    _triggerEmpAnimation();
  }

  void _handlePrimaryTap(int r, int c) {
    if (_gameOver) return;

    if (_activeTool == ActiveTool.flag) {
      _toggleFlag(r, c);
      return;
    }
    if (_activeTool == ActiveTool.patch) {
      if (_firstClick) {
        _populateBoard(r, c);
        _firstClick = false;
        _startTimer();
      }
      _executePatch(r, c);
      return;
    }
    if (_activeTool == ActiveTool.radar) {
      if (_firstClick) {
        _populateBoard(r, c);
        _firstClick = false;
        _startTimer();
      }
      _executeRadar(r, c);
      return;
    }

    final tile = _tiles[r][c];

    if (tile.revealed && !tile.isGlitch && tile.adjacentGlitches > 0) {
      _chordReveal(r, c);
      return;
    }

    if (_firstClick) {
      _sweepTile(r, c);
      return;
    }

    if (_flagFirstMode) {
      _toggleFlag(r, c);
    } else {
      _sweepTile(r, c);
    }
  }

  void _handleQuickHold(int r, int c) {
    if (_gameOver) return;
    final tile = _tiles[r][c];

    if (tile.revealed && !tile.isGlitch && tile.adjacentGlitches > 0) {
      _chordReveal(r, c);
      return;
    }

    if (_flagFirstMode) {
      _sweepTile(r, c);
    } else {
      _toggleFlag(r, c);
    }
  }

  void _sweepTile(int r, int c) {
    if (_gameOver) return;
    if (_firstClick) {
      _populateBoard(r, c);
      _firstClick = false;
      _startTimer();
    }

    final tile = _tiles[r][c];
    if (tile.revealed || tile.flagged) return;

    setState(() {
      _tiles[r][c].revealDelayMs = 0;
      _revealTile(r, c, playSound: true);
      _updateTutorialCoach();
      _checkWin();
    });
  }

  void _chordReveal(int r, int c) {
    final tile = _tiles[r][c];
    final neighbors = _neighbors(r, c).toList();
    final flaggedCount =
        neighbors.where((pos) => _tiles[pos.$1][pos.$2].flagged).length;
    final hiddenUnflagged = neighbors
        .where((pos) =>
            !_tiles[pos.$1][pos.$2].revealed && !_tiles[pos.$1][pos.$2].flagged)
        .toList();

    if (hiddenUnflagged.isEmpty) return;

    if (flaggedCount != tile.adjacentGlitches) {
      setState(() {
        _statusFeed =
            'Flag ${tile.adjacentGlitches} neighbor(s) around (${r + 1}, ${c + 1}) to chord-sweep.';
      });
      return;
    }

    setState(() {
      bool played = false;
      for (final (nr, nc) in hiddenUnflagged) {
        if (_gameOver) break;
        _revealTile(nr, nc, playSound: !played);
        played = true;
      }
      _checkWin();
    });
  }

  void _toggleFlag(int r, int c) {
    if (_gameOver || _firstClick) {
      if (_firstClick) {
        setState(() => _statusFeed = 'Sweep your first tile before flagging.');
      }
      return;
    }
    final tile = _tiles[r][c];
    if (tile.revealed) return;

    HapticFeedback.selectionClick();
    _audio.play('flag');
    setState(() {
      tile.flagged = !tile.flagged;
    if (tile.flagged) _placedAnyFlagThisGame = true;
      if (!tile.flagged) tile.empLocked = false;
      _statusFeed = tile.flagged
          ? 'Flagged tile (${r + 1}, ${c + 1}).'
          : 'Removed flag at (${r + 1}, ${c + 1}).';
      _updateTutorialCoach();
      _checkWin();
    });
  }

  void _executePatch(int r, int c) {
    final tile = _tiles[r][c];
    if (tile.revealed) return;

    HapticFeedback.mediumImpact();
    _audio.play('ability');

    setState(() {
      _energy -= 2;
      _activeTool = ActiveTool.none;
      tile.encryptionLayers = 0;

      if (tile.isGlitch) {
        tile.isGlitch = false;
        tile.revealed = true;
        tile.flagged = false;
        tile.patched = true;
        _statGlitchesPatched++;
        _statusFeed = 'Patched a Glitch at (${r + 1}, ${c + 1})!';
        for (final (nr, nc) in _neighbors(r, c)) {
          final nt = _tiles[nr][nc];
          if (!nt.isGlitch) {
            nt.adjacentGlitches = max(0, nt.adjacentGlitches - 1);
          }
        }
      } else {
        _statusFeed = 'Tile (${r + 1}, ${c + 1}) was clean—sweeping normally.';
        _revealTile(r, c, playSound: false);
      }
      _checkWin();
    });
  }

  void _executeRadar(int r, int c) {
    HapticFeedback.mediumImpact();
    _audio.play('ability');

    setState(() {
      _energy -= _radarCost;
      _activeTool = ActiveTool.none;

      int found = 0;
      final area = [(r, c), ..._neighbors(r, c)];
      for (final (ar, ac) in area) {
        final t = _tiles[ar][ac];
        if (!t.revealed) {
          t.scanned = true;
          if (t.isGlitch) {
            found++;
            t.scannedGlitch = true;
          }
        }
      }
      _statusFeed =
          'Radar detected $found Glitch(es) around (${r + 1}, ${c + 1}).';
    });
    _triggerRadarAnimation(r, c);
  }

  void _revealTile(int r, int c, {bool playSound = false}) {
    final tile = _tiles[r][c];
    if (tile.revealed || tile.flagged) return;

    if (tile.encryptionLayers > 0) {
      if (!playSound) return;
      tile.encryptionLayers = 0;
      _statFirewallsCracked++;
      final bounty = _activeConfig.isOverclock &&
          _activeDirective == OverclockDirective.firewallBounty;
      if (bounty) _energy += 1;
      HapticFeedback.mediumImpact();
      _audio.play(bounty ? 'energy' : 'crack');
      _statusFeed = bounty
          ? 'Firewall cracked (+1⚡ Bounty)! Tap again to decrypt.'
          : 'Cracked firewall at (${r + 1}, ${c + 1})! Tap again to decrypt.';
      return;
    }

    tile.revealed = true;

    if (tile.isGlitch) {
      _comboCount = 0;
      if (_aegisBufferActive) {
        _aegisBufferActive = false;
        tile.patched = true;
        HapticFeedback.mediumImpact();
        _audio.play('patch');
        _statusFeed =
            '💠 Aegis Protocol auto-patched Glitch at (${r + 1}, ${c + 1})! Shields intact.';
        return;
      }
      if (_hullDeflectChance > 0 && _rng.nextDouble() < _hullDeflectChance) {
        tile.patched = true;
        HapticFeedback.mediumImpact();
        _audio.play('patch');
        _statusFeed =
            '🛡️ Reinforced Hull deflected Glitch at (${r + 1}, ${c + 1})!';
        return;
      }
      tile.triggeredGlitch = true;
      HapticFeedback.heavyImpact();
      _audio.play('hit');
      _triggerHitAnimation();
      if (_isBlitzMode) {
        final nextTime = max(0, _elapsedSeconds.value - 8);
        _elapsedSeconds.value = nextTime;
        _statusFeed = '⏱️ Glitch Penalty (-8s) at (${r + 1}, ${c + 1})!';
        if (nextTime <= 0) {
          _endGame(won: false);
        }
        return;
      }
      _shields -= 1;
      _statusFeed =
          'Hit a Glitch at (${r + 1}, ${c + 1})! $_shields Shield(s) left.';
      if (_shields <= 0) {
        _endGame(won: false);
      }
      return;
    }

    _runTilesSwept++;
    _lastSweptPos = (r, c);
    if (playSound) {
      final now = DateTime.now();
      if (_lastSafeRevealAt != null &&
          now.difference(_lastSafeRevealAt!).inMilliseconds <= 2200) {
        _comboCount++;
      } else {
        _comboCount = 1;
      }
      _lastSafeRevealAt = now;
      if (_comboCount > _runPeakCombo) _runPeakCombo = _comboCount;

      if (_comboCount > 0 && _comboCount % 10 == 0) {
        _energy += 1;
        final siphon = _activeConfig.isOverclock &&
            _activeDirective == OverclockDirective.kineticSiphon &&
            _shields < 3;
        if (siphon) {
          _shields++;
          _statusFeed =
              '🔥 $_comboCount× Combo + Kinetic Siphon! +1⚡ & +1🛡️ restored!';
        } else {
          _statusFeed = '🔥 $_comboCount× Sweep Combo! +1⚡ Energy Surge!';
        }
        _audio.play('energy');
      }
    }

    final revealedCount = _tiles
        .expand((row) => row)
        .where((t) => t.revealed && !t.isGlitch)
        .length;
    final energyInterval = (_activeConfig.isOverclock &&
            _activeDirective == OverclockDirective.overchargeCapacitor)
        ? 4
        : 5;
    bool earnedEnergy = false;
    if (revealedCount % energyInterval == 0) {
      _energy += 1;
      earnedEnergy = true;
    }

    if (tile.warpTarget != null) {
      if (playSound) _audio.play('warp');
      HapticFeedback.mediumImpact();
      _statWarpsTaken++;
      final (tr, tc) = tile.warpTarget!;
      tile.warpTriggered = true;
      _tiles[tr][tc].warpTriggered = true;
      _tiles[tr][tc].encryptionLayers = 0;
      _triggerWarpAnimation();
      if (_activeConfig.isOverclock &&
          _activeDirective == OverclockDirective.quantumLink) {
        for (final (sr, sc) in [(tr, tc), ..._neighbors(tr, tc)]) {
          final st = _tiles[sr][sc];
          if (!st.revealed) {
            st.scanned = true;
            if (st.isGlitch) st.scannedGlitch = true;
          }
        }
        _statusFeed =
            '🔗 Quantum Warp (${r + 1},${c + 1}) → (${tr + 1},${tc + 1}) + 3×3 Exit Scan!';
      } else {
        _statusFeed =
            'Warp Node jumped from (${r + 1}, ${c + 1}) to (${tr + 1}, ${tc + 1})!';
      }
      if (!_tiles[tr][tc].revealed) {
        _revealTile(tr, tc, playSound: false);
      }
      return;
    }

    if (playSound) {
      HapticFeedback.lightImpact();
      _audio.play(earnedEnergy ? 'energy' : 'click');
    }

    if (tile.adjacentGlitches == 0) {
      for (final (nr, nc) in _neighbors(r, c)) {
        final neighbor = _tiles[nr][nc];
        if (!neighbor.revealed && !neighbor.flagged) {
          neighbor.revealDelayMs = (tile.revealDelayMs + 16).clamp(0, 240);
        }
        _revealTile(nr, nc, playSound: false);
      }
    }
  }

  int _computeBoard3BV() {
    final visited = List.generate(_rows, (_) => List.filled(_cols, false));
    int clicks = 0;

    for (int r = 0; r < _rows; r++) {
      for (int c = 0; c < _cols; c++) {
        final t = _tiles[r][c];
        if (t.isGlitch || t.adjacentGlitches != 0 || visited[r][c]) continue;
        clicks++;
        final queue = <(int, int)>[(r, c)];
        visited[r][c] = true;
        while (queue.isNotEmpty) {
          final (cr, cc) = queue.removeLast();
          for (final (nr, nc) in _neighbors(cr, cc)) {
            final nt = _tiles[nr][nc];
            if (nt.isGlitch || visited[nr][nc]) continue;
            visited[nr][nc] = true;
            if (nt.adjacentGlitches == 0) {
              queue.add((nr, nc));
            }
          }
        }
      }
    }

    for (int r = 0; r < _rows; r++) {
      for (int c = 0; c < _cols; c++) {
        final t = _tiles[r][c];
        if (!t.isGlitch && !visited[r][c]) {
          clicks++;
        }
      }
    }
    return max(1, clicks);
  }

  void _recordRecentSeed(String codeStr) {
    _recentSeeds.remove(codeStr);
    _recentSeeds.insert(0, codeStr);
    if (_recentSeeds.length > 10) {
      _recentSeeds = _recentSeeds.sublist(0, 10);
    }
  }

  void _evaluateAchievements({bool defeatedBoss = false}) {
    final newlyUnlocked = <TacticalAchievement>[];

    void check(String id, bool condition) {
      if (condition && !_unlockedAchievements.contains(id)) {
        _unlockedAchievements.add(id);
        newlyUnlocked.add(kAchievements.firstWhere((a) => a.id == id));
      }
    }

    check('first_boot', _statSectorsCleared >= 1);
    check('ghost_protocol', _statNoFlagWins >= 1);
    check('speed_demon', _best3bvPerSec >= 2.0);
    check('blitz_runner', _bestBlitzBoards >= 5);
    check('boss_slayer', defeatedBoss);
    check('cyber_veteran', _dailyStreak >= 3);

    if (newlyUnlocked.isNotEmpty) {
      int bonus = 0;
      for (final a in newlyUnlocked) {
        bonus += a.rewardShards;
      }
      _dataShards += bonus;
      final first = newlyUnlocked.first;
      _statusFeed =
          '${first.icon} Achievement Unlocked: ${first.title} (+$bonus💎)!';
      _audio.play('energy');
    }
  }

  void _checkWin() {
    if (_gameOver) return;
    final safeUnrevealed = _tiles
        .expand((row) => row)
        .any((t) => !t.isGlitch && !t.revealed);
    if (!safeUnrevealed) {
      _endGame(won: true);
    }
  }

  void _endGame({required bool won}) {
    _stopTimer();
    _gameOver = true;
    _statGamesPlayed++;

    for (final row in _tiles) {
      for (final t in row) {
        if (t.isGlitch && !t.revealed) {
          t.revealed = true;
        }
      }
    }

    if (won) {
      _levelCleared = true;
      _statSectorsCleared++;
      _audio.play('win');
      _triggerWinCascade();
      final cfg = _activeConfig;

      if (cfg.isBlitz) {
        _blitzBoardsCleared++;
        if (_blitzBoardsCleared > _bestBlitzBoards) {
          _bestBlitzBoards = _blitzBoardsCleared;
        }
        _dataShards += 8;
        _elapsedSeconds.value = min(90, _elapsedSeconds.value + 12);
        _evaluateAchievements();
        _saveProgress();
        _loadBlitzMode(keepChain: true);
        return;
      } else if (cfg.isCustom) {
        _statusFeed =
            'Custom Seed $_shareCode Cleared in ${_elapsedSeconds.value}s!';
      } else if (cfg.isDaily) {
        if (_lastDailyWinDate != _todayKey) {
          _dailyStreak =
              (_lastDailyWinDate == _yesterdayKey) ? _dailyStreak + 1 : 1;
          _lastDailyWinDate = _todayKey;
        }
        final isNewBest =
            _dailyBestTime == null || _elapsedSeconds.value < _dailyBestTime!;
        if (isNewBest) {
          _dailyBestTime = _elapsedSeconds.value;
        }
        final earned = 30 + min<int>(20, _dailyStreak * 2);
        _dataShards += earned;
        _statusFeed =
            'Daily Cleared in ${_elapsedSeconds.value}s (+$earned💎)! Streak: $_dailyStreak day(s) 🔥';
      } else if (cfg.isTutorial) {
        _statusFeed =
            'Training Complete in ${_elapsedSeconds.value}s! Tap "Next Sector" to begin Sector 01.';
      } else if (cfg.isOverclock) {
        if (_overclockWave > _bestOverclockWave) {
          _bestOverclockWave = _overclockWave;
        }
        final wave3bv = _computeBoard3BV() / max(1, _elapsedSeconds.value);
        if (wave3bv > _runBest3bvSec) _runBest3bvSec = wave3bv;
        final bossBonus = _activeBoss != null ? 25 : 0;
        final waveShards = 15 + (_overclockWave * 4) + bossBonus;
        _dataShards += waveShards;
        _statusFeed = _activeBoss != null
            ? '🏆 BOSS DEFEATED! Wave $_overclockWave (+$waveShards💎 incl. +25💎 Bounty)!'
            : 'Wave $_overclockWave Cleared (+$waveShards💎 • ${wave3bv.toStringAsFixed(2)} 3BV/s)! Tap "Next Wave" to push further.';
      } else {
        if (_levelIdx + 1 > _maxUnlockedLevel &&
            _levelIdx + 1 < kLevels.length) {
          _maxUnlockedLevel = _levelIdx + 1;
        }
        final prevBest = _bestTimes[_levelIdx];
        final isNewBest = prevBest == null || _elapsedSeconds.value < prevBest;
        if (isNewBest) {
          _bestTimes[_levelIdx] = _elapsedSeconds.value;
        }
        _showWinBurst = true;
        if (!_placedAnyFlagThisGame) {
          _statNoFlagWins++;
        }
        final elapsed = max(1, _elapsedSeconds.value);
        _last3bv = _computeBoard3BV();
        _last3bvPerSec = _last3bv / elapsed;
        if (_last3bvPerSec > _best3bvPerSec) {
          _best3bvPerSec = _last3bvPerSec;
        }
        _recordRecentSeed(_shareCode);

        final nfBonus = !_placedAnyFlagThisGame ? 10 : 0;
        final sectorShards = 15 + (_levelIdx * 5) + nfBonus;
        _dataShards += sectorShards;

        final recordTag = isNewBest ? ' (New Best!)' : '';
        final nfTag = !_placedAnyFlagThisGame ? ' • NF' : '';
        final bvTag = ' • ${_last3bv}BV (${_last3bvPerSec.toStringAsFixed(2)}/s)$nfTag • +$sectorShards💎';
        _statusFeed = _levelIdx == 5
            ? 'Core Matrix Cleared in ${_elapsedSeconds.value}s$recordTag$bvTag! Overclock Mode unlocked!'
            : 'Sector Cleared in ${_elapsedSeconds.value}s$recordTag$bvTag!';
      }
      _evaluateAchievements(
        defeatedBoss: cfg.isOverclock && _activeBoss != null,
      );
      _saveProgress();
    } else {
      _saveProgress();
      if (_isBlitzMode) {
        final shardsEarned = _blitzBoardsCleared * 8;
        _statusFeed =
            '⏱️ Time Up! Cleared $_blitzBoardsCleared board(s) (Best: $_bestBlitzBoards • +$shardsEarned💎)';
      } else if (_customConfig != null) {
        _statusFeed = 'Seed $_shareCode failed! Tap refresh to retry.';
      } else if (_isDailyMode) {
        _statusFeed = 'Daily Challenge failed! Tap refresh to retry today\'s seed.';
      } else {
        if (kLevels[_levelIdx].isOverclock) {
          _statusFeed =
              'Overclock failed on Wave $_overclockWave! Tap refresh to restart.';
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _showOverclockSummaryDialog();
          });
        } else {
          _statusFeed = 'Out of Shields! Tap the refresh icon to try again.';
        }
      }
    }
  }

  void _showOverclockSummaryDialog() {
    showDialog<void>(
      context: context,
      builder: (context) {
        final scheme = Theme.of(context).colorScheme;
        Widget row(String label, String value) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(label, style: TextStyle(color: scheme.onSurfaceVariant)),
                  Text(value,
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ],
              ),
            );

        return AlertDialog(
          icon: Icon(Icons.bolt_rounded, color: scheme.primary, size: 32),
          title: const Text('Overclock Run Summary'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              row('Waves Reached', 'Wave $_overclockWave (Best: $_bestOverclockWave)'),
              row('Tiles Swept', '$_runTilesSwept'),
              row('Peak Sweep Combo', '$_runPeakCombo×'),
              row(
                'Peak Wave Speed',
                _runBest3bvSec > 0
                    ? '${_runBest3bvSec.toStringAsFixed(2)} 3BV/s'
                    : '—',
              ),
              if (_runDirectivesDrafted.isNotEmpty) ...[
                const Divider(height: 18),
                Text(
                  'Directives Drafted:',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _runDirectivesDrafted
                      .map((d) => Chip(
                            visualDensity: VisualDensity.compact,
                            label: Text('${d.icon} ${d.title}'),
                          ))
                      .toList(),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
            FilledButton.icon(
              onPressed: () {
                Navigator.pop(context);
                _loadLevel(_levelIdx);
              },
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('New Run'),
            ),
          ],
        );
      },
    );
  }

  void _copyCurrentSeed() {
    Clipboard.setData(ClipboardData(text: _shareCode));
    HapticFeedback.selectionClick();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Copied board seed $_shareCode to clipboard'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _showDirectivePicker() {
    List<OverclockDirective> drawChoices() {
      final pool = List<OverclockDirective>.from(OverclockDirective.values)
        ..shuffle(_rng);
      return pool.take(3).toList();
    }

    var choices = drawChoices();

    showModalBottomSheet<void>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      showDragHandle: false,
      builder: (context) {
        final scheme = Theme.of(context).colorScheme;
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.memory_rounded, color: scheme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Wave ${_overclockWave + 1} Directive',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                    ),
                    if (_runRerollsLeft > 0)
                      TextButton.icon(
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          setState(() => _runRerollsLeft--);
                          setSheetState(() => choices = drawChoices());
                        },
                        icon: const Icon(Icons.casino_rounded, size: 18),
                        label: Text('Reroll ($_runRerollsLeft)'),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Choose 1 modifier for the next Overclock wave:',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
                const SizedBox(height: 14),
                ...choices.map((dir) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () {
                        HapticFeedback.mediumImpact();
                        Navigator.pop(context);
                        _overclockWave++;
                        _activeDirective = dir;
                        _loadLevel(_levelIdx, keepOverclockRun: true);
                        setState(() {
                          _statusFeed =
                              'Wave $_overclockWave [${dir.icon} ${dir.title}]: ${dir.upside}';
                        });
                      },
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: scheme.outlineVariant),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${dir.icon}  ${dir.title}',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '+ ${dir.upside}',
                              style: TextStyle(
                                color: scheme.primary,
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '- ${dir.downside}',
                              style: TextStyle(
                                color: scheme.error,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
            );
          },
        );
      },
    );
  }


  void _showKernelUpgradesSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        final scheme = Theme.of(context).colorScheme;
        return StatefulBuilder(
          builder: (context, setSheetState) {
            Widget upgradeCard({
              required String icon,
              required String title,
              required String subtitle,
              required int tier,
              required VoidCallback onBuy,
            }) {
              final maxed = tier >= 3;
              final cost = (tier + 1) * 40;
              final canAfford = !maxed && _dataShards >= cost;

              return Card(
                margin: const EdgeInsets.only(bottom: 10),
                color: scheme.surfaceContainerHigh,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Text(icon, style: const TextStyle(fontSize: 28)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  title,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: scheme.primaryContainer,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    maxed ? 'MAX' : 'Tier $tier/3',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: scheme.onPrimaryContainer,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              subtitle,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: canAfford
                            ? () {
                                HapticFeedback.mediumImpact();
                                _audio.play('energy');
                                setState(() {
                                  _dataShards -= cost;
                                  onBuy();
                                });
                                _saveProgress();
                                setSheetState(() {});
                              }
                            : null,
                        child: Text(maxed ? 'Maxed' : '$cost💎'),
                      ),
                    ],
                  ),
                ),
              );
            }

            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Kernel Upgrades',
                          style: Theme.of(context)
                              .textTheme
                              .titleLarge
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        Chip(
                          avatar: const Text('💎'),
                          label: Text(
                            '$_dataShards Shards',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Earn Data Shards by clearing Sectors, Daily seeds, and Overclock waves.',
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 14),
                    upgradeCard(
                      icon: '⚡',
                      title: 'Capacitor Expansion',
                      subtitle:
                          'Start every run with +$_upgCapacitor⚡ Energy (Next: +${min(3, _upgCapacitor + 1)}⚡)',
                      tier: _upgCapacitor,
                      onBuy: () => _upgCapacitor++,
                    ),
                    upgradeCard(
                      icon: '🛡️',
                      title: 'Reinforced Hull',
                      subtitle:
                          'Max $_maxShields🛡️ Shields • ${(_hullDeflectChance * 100).round()}% Glitch deflect chance',
                      tier: _upgHull,
                      onBuy: () => _upgHull++,
                    ),
                    upgradeCard(
                      icon: '📡',
                      title: 'Subroutine Overclock',
                      subtitle:
                          'T1: Radar costs 2⚡ • T2: EMP costs 3⚡ • T3: Overclock efficiency',
                      tier: _upgSubroutine,
                      onBuy: () => _upgSubroutine++,
                    ),
                    upgradeCard(
                      icon: '🎲',
                      title: 'Directive Reroll',
                      subtitle:
                          'Start Overclock runs with $_upgReroll Directive reroll(s) (Next: ${min(3, _upgReroll + 1)})',
                      tier: _upgReroll,
                      onBuy: () => _upgReroll++,
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showRecentSeedsSheet() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) {
        final scheme = Theme.of(context).colorScheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Recent Seed History',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 10),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _recentSeeds.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (context, idx) {
                      final seedCode = _recentSeeds[idx];
                      return ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        tileColor: scheme.surfaceContainerHigh,
                        leading: const Icon(Icons.tag_rounded),
                        title: Text(
                          seedCode,
                          style: const TextStyle(fontFamily: 'monospace'),
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.copy_rounded, size: 20),
                          tooltip: 'Copy Seed',
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: seedCode));
                            HapticFeedback.selectionClick();
                            Navigator.pop(context);
                            setState(() => _statusFeed = 'Copied $seedCode');
                          },
                        ),
                        onTap: () {
                          Navigator.pop(context);
                          final parts = seedCode.split('-');
                          if (parts.length == 2) {
                            final sz = int.tryParse(parts[0]) ?? 10;
                            final parsedSeed = int.tryParse(parts[1], radix: 36) ??
                                parts[1].hashCode;
                            _loadCustomSeed(gridSize: sz, seed: parsedSeed);
                          }
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showCustomSeedDialog() {
    final controller = TextEditingController(text: _shareCode);
    int selectedSize = _rows == 8 || _rows == 12 ? _rows : 10;

    showDialog<void>(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('Custom Seed'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Enter a shared seed code (e.g. 10-8K49M2) or custom text to play the exact same layout:',
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: controller,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: 'Seed Code',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text('Grid Size (if entering custom text):'),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    children: [8, 10, 12].map((sz) {
                      return ChoiceChip(
                        label: Text('$sz×$sz'),
                        selected: selectedSize == sz,
                        onSelected: (_) =>
                            setDialogState(() => selectedSize = sz),
                      );
                    }).toList(),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    final randomSeed = Random().nextInt(2176782336);
                    Navigator.pop(context);
                    _loadCustomSeed(gridSize: selectedSize, seed: randomSeed);
                  },
                  child: const Text('Random Seed'),
                ),
                FilledButton(
                  onPressed: () {
                    final raw = controller.text.trim().toUpperCase();
                    int size = selectedSize;
                    int parsedSeed;

                    final parts = raw.split('-');
                    if (parts.length == 2 &&
                        (parts[0] == '8' ||
                            parts[0] == '10' ||
                            parts[0] == '12')) {
                      size = int.parse(parts[0]);
                      parsedSeed = int.tryParse(parts[1], radix: 36) ??
                          parts[1].hashCode;
                    } else if (raw.isNotEmpty) {
                      parsedSeed =
                          int.tryParse(raw, radix: 36) ?? raw.hashCode;
                    } else {
                      parsedSeed = Random().nextInt(2176782336);
                    }

                    Navigator.pop(context);
                    _loadCustomSeed(gridSize: size, seed: parsedSeed);
                  },
                  child: const Text('Launch'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showAchievementsAndThemesSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        final scheme = Theme.of(context).colorScheme;
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final unlockedCount = _unlockedAchievements.length;
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Cybernetic Themes',
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.bold),
                          ),
                          Text(
                            '$unlockedCount/${kAchievements.length} Unlocked',
                            style: TextStyle(
                              color: scheme.primary,
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: CyberTheme.values.map((theme) {
                          final unlocked =
                              unlockedCount >= theme.requiredAchievements;
                          final selected = widget.activeTheme == theme;
                          return ChoiceChip(
                            avatar: Text(unlocked ? theme.icon : '🔒'),
                            label: Text(
                              unlocked
                                  ? theme.title
                                  : '${theme.title} (${theme.requiredAchievements}🏆)',
                            ),
                            selected: selected,
                            onSelected: unlocked
                                ? (_) {
                                    HapticFeedback.selectionClick();
                                    widget.onThemeChanged(theme);
                                    _saveProgress();
                                    setSheetState(() {});
                                  }
                                : null,
                          );
                        }).toList(),
                      ),
                      const Divider(height: 24),
                      Text(
                        'Tactical Achievements',
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 10),
                      ...kAchievements.map((ach) {
                        final done = _unlockedAchievements.contains(ach.id);
                        return Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          color: done
                              ? scheme.primaryContainer.withValues(alpha: 0.45)
                              : scheme.surfaceContainerHigh,
                          child: ListTile(
                            leading: Text(
                              done ? ach.icon : '🔒',
                              style: const TextStyle(fontSize: 24),
                            ),
                            title: Text(
                              ach.title,
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            subtitle: Text(ach.desc),
                            trailing: Chip(
                              label: Text(
                                done ? 'Cleared' : '+${ach.rewardShards}💎',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showStatsSheet() {
    final winRate = _statGamesPlayed > 0
        ? ((_statSectorsCleared / _statGamesPlayed) * 100).round()
        : 0;

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) {
        final scheme = Theme.of(context).colorScheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.bar_chart_rounded, color: scheme.primary),
                    const SizedBox(width: 8),
                    Text(
                      'Career Stats',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const Spacer(),
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        _copyCurrentSeed();
                      },
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: Text(_shareCode),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    _StatCard(
                      label: 'Sectors Cleared',
                      value: '$_statSectorsCleared',
                    ),
                    _StatCard(
                      label: 'Win Rate',
                      value: '$winRate%',
                    ),
                    _StatCard(
                      label: 'Daily Streak',
                      value: '$_dailyStreak🔥',
                    ),
                    _StatCard(
                      label: 'Best Overclock',
                      value: 'Wave $_bestOverclockWave',
                    ),
                    _StatCard(
                      label: 'Best Blitz Chain',
                      value: '$_bestBlitzBoards Boards',
                    ),
                    _StatCard(
                      label: 'Glitches Patched',
                      value: '$_statGlitchesPatched',
                    ),
                    _StatCard(
                      label: 'EMP Pulses',
                      value: '$_statEmpFired',
                    ),
                    _StatCard(
                      label: 'Firewalls Cracked',
                      value: '$_statFirewallsCracked',
                    ),
                    _StatCard(
                      label: 'Warp Jumps',
                      value: '$_statWarpsTaken',
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showSectorPicker() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) {
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                leading: Icon(
                  _isTodayDailyCleared
                      ? Icons.verified_rounded
                      : Icons.calendar_today_rounded,
                  color: Theme.of(context).colorScheme.primary,
                ),
                title: Text('Daily Challenge (#$_todayKey)'),
                subtitle: Text(
                  _dailyBestTime != null
                      ? 'Streak: $_dailyStreak🔥 • Today\'s Best: ${_dailyBestTime}s'
                      : '10×10 • 18 Glitches • 4 🔒 • Streak: $_dailyStreak🔥',
                ),
                selected: _isDailyMode,
                onTap: () {
                  Navigator.pop(context);
                  _loadDailyChallenge();
                },
              ),
              ListTile(
                leading: Icon(
                  Icons.timer_rounded,
                  color: Theme.of(context).colorScheme.tertiary,
                ),
                title: const Text('Blitz Mode (Time Attack)'),
                subtitle: Text(
                  '45s clock • +12s per clear • -8s per Glitch • Best: $_bestBlitzBoards',
                ),
                selected: _isBlitzMode,
                onTap: () {
                  Navigator.pop(context);
                  _loadBlitzMode();
                },
              ),
              ListTile(
                leading: Icon(
                  Icons.tag_rounded,
                  color: Theme.of(context).colorScheme.secondary,
                ),
                title: const Text('Custom Seed'),
                subtitle: Text('Play or share a board code • Current: $_shareCode'),
                selected: _customConfig != null,
                onTap: () {
                  Navigator.pop(context);
                  _showCustomSeedDialog();
                },
              ),
              if (_recentSeeds.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.history_rounded),
                  title: const Text('Recent Seed History'),
                  subtitle: Text('${_recentSeeds.length} saved board codes • Tap to replay or copy'),
                  onTap: () {
                    Navigator.pop(context);
                    _showRecentSeedsSheet();
                  },
                ),
              const Divider(height: 1),
              ...List.generate(kLevels.length, (idx) {
                final lvl = kLevels[idx];
                final unlocked = idx <= _maxUnlockedLevel;
                final lockInfo =
                    lvl.encryptedTiles > 0 ? ' • ${lvl.encryptedTiles} 🔒' : '';
                final subtitle = lvl.isTutorial
                    ? 'Interactive guide • Shields, Firewalls, Warps & Power-Ups'
                    : (lvl.isOverclock
                    ? (unlocked
                        ? 'Endless scaling • Best Wave: $_bestOverclockWave'
                        : 'Clear Sector 05 to unlock')
                    : (_bestTimes[idx] != null
                        ? '${lvl.rows}×${lvl.cols} • ${lvl.glitches} Glitches$lockInfo • Best: ${_bestTimes[idx]}s'
                        : '${lvl.rows}×${lvl.cols} • ${lvl.glitches} Glitches$lockInfo'));

                return ListTile(
                  enabled: unlocked,
                  leading: Icon(
                    unlocked
                        ? (!_isDailyMode &&
                                _customConfig == null &&
                                idx == _levelIdx
                            ? Icons.play_circle_filled_rounded
                            : Icons.check_circle_outline_rounded)
                        : Icons.lock_outline_rounded,
                  ),
                  title: Text(lvl.name),
                  subtitle: Text(subtitle),
                  selected:
                      !_isDailyMode && _customConfig == null && idx == _levelIdx,
                  onTap: unlocked
                      ? () {
                          Navigator.pop(context);
                          _loadLevel(idx);
                        }
                      : null,
                );
              }),
            ],
          ),
        );
      },
    );
  }

  void _showAbout() {
    showDialog<void>(
      context: context,
      builder: (context) {
        return AlertDialog(
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Image.asset('assets/icon.png', width: 56, height: 56),
              ),
              const SizedBox(height: 12),
              Text(
                'ByteSweeper',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                'Developed by Faisal Almalahy',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }

  Color _numberColor(int n) {
    switch (n) {
      case 1:
        return const Color(0xFF3584E4);
      case 2:
        return const Color(0xFF2EC27E);
      case 3:
        return const Color(0xFFE5A50A);
      case 4:
        return const Color(0xFFFF7800);
      default:
        return const Color(0xFFE01B24);
    }
  }

  Widget _buildTile(Tile tile, double size) {
    final scheme = Theme.of(context).colorScheme;
    Color bg = scheme.surfaceContainerHigh;
    Color fg = scheme.onSurface;
    String label = '';

    if (tile.revealed) {
      if (tile.isGlitch) {
        bg = scheme.errorContainer;
        fg = scheme.onErrorContainer;
        label = '👾';
      } else if (tile.patched) {
        bg = scheme.surfaceContainerLowest;
        fg = scheme.primary;
        label = '✓';
      } else if (tile.warpTarget != null) {
        bg = scheme.primaryContainer;
        fg = scheme.onPrimaryContainer;
        label = '⇄';
      } else {
        bg = scheme.surfaceContainerLowest;
        if (tile.adjacentGlitches > 0) {
          final isBlackedOut = _activeBoss == BossAnomaly.blackoutSector &&
              !_gameOver &&
              !tile.scanned &&
              _lastSweptPos != null &&
              max((tile.r - _lastSweptPos!.$1).abs(),
                      (tile.c - _lastSweptPos!.$2).abs()) >
                  3;
          if (isBlackedOut) {
            label = '?';
            fg = scheme.onSurfaceVariant.withValues(alpha: 0.55);
          } else {
            label = tile.isLiarTile ? '${tile.adjacentGlitches}?' : '${tile.adjacentGlitches}';
            fg = tile.isLiarTile
                ? scheme.error
                : _numberColor(tile.adjacentGlitches).harmonizeWith(scheme.primary);
          }
        }
      }
    } else if (tile.flagged) {
      bg = scheme.tertiaryContainer;
      fg = scheme.onTertiaryContainer;
      label = '🚩';
    } else if (tile.encryptionLayers > 0) {
      bg = scheme.secondaryContainer;
      fg = scheme.onSecondaryContainer;
      label = '🔒';
    } else if (tile.scannedGlitch) {
      fg = scheme.error;
      label = '!';
    }

    final bool isRadarTarget = _radarController.isAnimating &&
        _radarCenter != null &&
        (tile.r - _radarCenter!.$1).abs() <= 1 &&
        (tile.c - _radarCenter!.$2).abs() <= 1;
    final bool hasTileAnim = _winController.isAnimating ||
        (_warpController.isAnimating && tile.warpTriggered) ||
        (_empController.isAnimating && tile.empLocked) ||
        isRadarTarget;

    final tileLabel = Text(
      label,
      style: TextStyle(
        fontFamily: 'monospace',
        fontWeight: FontWeight.bold,
        fontSize: (size * 0.45).clamp(11.0, 18.0),
        color: fg,
      ),
    );

    Widget tileWidget;
    final hintPos = _tutorialHintTile;
    final bool isTutorialTarget =
        hintPos != null && hintPos.$1 == tile.r && hintPos.$2 == tile.c;

    if (!hasTileAnim) {
      tileWidget = AnimatedContainer(
        duration: Duration(milliseconds: 140 + tile.revealDelayMs),
        curve: Curves.easeOutCubic,
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(6),
          border: isTutorialTarget
              ? Border.all(color: scheme.primary, width: 2.5)
              : (_highlightedNeighbors.contains((tile.r, tile.c)) && !tile.revealed
                  ? Border.all(
                      color: tile.flagged ? scheme.tertiary : scheme.primary,
                      width: 2.2,
                    )
              : (tile.scanned && !tile.revealed
                  ? Border.all(color: scheme.primary, width: 2)
                  : (tile.triggeredGlitch
                      ? Border.all(color: scheme.error, width: 2)
                      : (tile.encryptionLayers > 0 && !tile.revealed
                          ? Border.all(
                              color: scheme.secondary.withValues(alpha: 0.65),
                              width: 1.5,
                            )
                          : null)))),
          boxShadow: tile.triggeredGlitch
              ? [
                  BoxShadow(
                    color: scheme.error.withValues(alpha: 0.45),
                    blurRadius: 10,
                    spreadRadius: 1,
                  ),
                ]
              : null,
        ),
        child: tileLabel,
      );
    } else {
      tileWidget = AnimatedBuilder(
        animation: Listenable.merge([
          if (_winController.isAnimating) _winController,
          if (_warpController.isAnimating && tile.warpTriggered) _warpController,
          if (_empController.isAnimating && tile.empLocked) _empController,
          if (isRadarTarget) _radarController,
        ]),
      builder: (context, child) {
        double scale = 1.0;
        Color effectiveBg = bg;
        Border? border = tile.scanned && !tile.revealed
            ? Border.all(color: scheme.primary, width: 2)
            : (tile.triggeredGlitch
                ? Border.all(color: scheme.error, width: 2)
                : (tile.encryptionLayers > 0 && !tile.revealed
                    ? Border.all(
                        color: scheme.secondary.withValues(alpha: 0.65),
                        width: 1.5,
                      )
                    : null));
        List<BoxShadow>? shadows = tile.triggeredGlitch
            ? [
                BoxShadow(
                  color: scheme.error.withValues(alpha: 0.45),
                  blurRadius: 10,
                  spreadRadius: 1,
                ),
              ]
            : null;

        // Radar 3x3 expanding sonar wave from center tile
        if (_radarController.isAnimating && _radarCenter != null) {
          final dr = (tile.r - _radarCenter!.$1).abs();
          final dc = (tile.c - _radarCenter!.$2).abs();
          if (dr <= 1 && dc <= 1) {
            final isCenter = dr == 0 && dc == 0;
            final start = isCenter ? 0.0 : 0.22;
            final localT =
                ((_radarController.value - start) / (1.0 - start))
                    .clamp(0.0, 1.0);
            final pulse = sin(localT * pi);
            scale += pulse * (isCenter ? 0.24 : 0.16);
            final sonarColor =
                tile.scannedGlitch ? scheme.error : scheme.primary;
            effectiveBg = Color.lerp(
                  effectiveBg,
                  tile.scannedGlitch
                      ? scheme.errorContainer
                      : scheme.primaryContainer,
                  pulse * 0.75,
                ) ??
                effectiveBg;
            border = Border.all(
              color: sonarColor.withValues(alpha: (0.3 + 0.7 * pulse).clamp(0.0, 1.0)),
              width: 2.2,
            );
            shadows = [
              BoxShadow(
                color: sonarColor.withValues(alpha: 0.48 * pulse),
                blurRadius: 12,
                spreadRadius: 1,
              ),
            ];
          }
        }

        if (tile.empLocked && _empController.isAnimating) {
          final pulse = sin(_empController.value * pi);
          scale += pulse * 0.28;
          border = Border.all(
            color: scheme.tertiary,
            width: 2.5,
          );
          shadows = [
            BoxShadow(
              color: scheme.tertiary.withValues(alpha: 0.55 * pulse),
              blurRadius: 14,
              spreadRadius: 2,
            ),
          ];
        }

        if (tile.warpTriggered && _warpController.isAnimating) {
          final pulse = sin(_warpController.value * pi);
          scale += pulse * 0.22;
          border = Border.all(
            color: scheme.primary.withValues(alpha: pulse),
            width: 2,
          );
          shadows = [
            BoxShadow(
              color: scheme.primary.withValues(alpha: 0.45 * pulse),
              blurRadius: 12,
              spreadRadius: 1,
            ),
          ];
        }

        if (_levelCleared && _winController.value > 0) {
          final maxDiag = max(1, (_rows - 1) + (_cols - 1));
          final diagNorm = (tile.r + tile.c) / maxDiag;
          final localT =
              ((_winController.value - diagNorm * 0.55) / 0.45).clamp(0.0, 1.0);
          final wave = sin(localT * pi);
          scale += wave * 0.16;
          if (!tile.isGlitch) {
            effectiveBg = Color.lerp(
                  bg,
                  scheme.primaryContainer,
                  wave * 0.65,
                ) ??
                bg;
          }
        }

        final box = Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: effectiveBg,
            borderRadius: BorderRadius.circular(6),
            border: border,
            boxShadow: shadows,
          ),
          child: child,
        );

        return scale == 1.0 ? box : Transform.scale(scale: scale, child: box);
      },
        child: tileLabel,
      );
    }

    if (tile.triggeredGlitch) {
      tileWidget = TweenAnimationBuilder<double>(
        key: ValueKey('glitch_${tile.r}_${tile.c}'),
        tween: Tween(begin: 0.0, end: 1.0),
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
        builder: (context, t, child) {
          final decay = 1.0 - t;
          final dx = sin(t * 6 * pi) * 4.5 * decay;
          final scale = 1.0 + sin(t * pi) * 0.24;
          return Transform.translate(
            offset: Offset(dx, 0),
            child: Transform.scale(
              scale: scale,
              child: child,
            ),
          );
        },
        child: tileWidget,
      );
    }

    return _QuickTileGesture(
      onTap: () => _handlePrimaryTap(tile.r, tile.c),
      onQuickHold: () => _handleQuickHold(tile.r, tile.c),
      onPressStart: () {
        if (!_gameOver && tile.revealed && tile.adjacentGlitches > 0) {
          final unrevealed = _neighbors(tile.r, tile.c)
              .where((pos) => !_tiles[pos.$1][pos.$2].revealed)
              .toSet();
          if (unrevealed.isNotEmpty) {
            setState(() => _highlightedNeighbors = unrevealed);
          }
        }
      },
      onPressEnd: () {
        if (_highlightedNeighbors.isNotEmpty) {
          setState(() => _highlightedNeighbors = const {});
        }
      },
      child: tileWidget,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cfg = _activeConfig;
    final scheme = Theme.of(context).colorScheme;
    final shieldsStr = cfg.isBlitz
        ? '⚡ BLITZ'
        : '${'🛡️' * _shields}${'○' * max(0, _maxShields - _shields)}';
    final comboSuffix = (!_gameOver && _comboCount >= 3) ? ' • $_comboCount×🔥' : '';
    final aegisSuffix = (!_gameOver && _aegisBufferActive) ? ' 💠' : '';
    final titleText = (cfg.isBlitz
        ? 'Blitz • Board ${_blitzBoardsCleared + 1}'
        : (cfg.isDaily
            ? 'Daily • $_dailyStreak🔥'
        : (cfg.isOverclock
            ? (_activeBoss != null
                ? 'Wave $_overclockWave • ${_activeBoss!.icon} ${_activeBoss!.title}'
                : (_activeDirective != null
                    ? 'Wave $_overclockWave • ${_activeDirective!.icon} ${_activeDirective!.title}'
                    : 'Overclock • Wave $_overclockWave'))
            : cfg.name))) + aegisSuffix + comboSuffix;

    return Scaffold(
      appBar: AppBar(
        title: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: _showAbout,
          child: Tooltip(
            message: 'About ByteSweeper',
            child: ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: Image.asset(
                'assets/icon.png',
                width: 34,
                height: 34,
                fit: BoxFit.cover,
              ),
            ),
          ),
        ),
        centerTitle: false,
        actions: [
          TextButton.icon(
            onPressed: _showKernelUpgradesSheet,
            icon: const Text('💎', style: TextStyle(fontSize: 15)),
            label: Text(
              '$_dataShards',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.emoji_events_rounded),
            tooltip: 'Achievements & Themes',
            onPressed: _showAchievementsAndThemesSheet,
          ),
          IconButton(
            icon: const Icon(Icons.bar_chart_rounded),
            tooltip: 'Career Stats & Seed',
            onPressed: _showStatsSheet,
          ),
          IconButton(
            icon: Icon(
              _flagFirstMode ? Icons.flag_rounded : Icons.touch_app_rounded,
              color: _flagFirstMode ? scheme.primary : null,
            ),
            tooltip: _flagFirstMode
                ? 'One-Handed: Tap Flags / Hold Sweeps'
                : 'Standard: Tap Sweeps / Hold Flags',
            onPressed: _toggleFlagFirstMode,
          ),
          IconButton(
            icon: Icon(
              _audio.muted
                  ? Icons.volume_off_rounded
                  : Icons.volume_up_rounded,
            ),
            tooltip: _audio.muted ? 'Unmute' : 'Mute',
            onPressed: () {
              setState(() => _audio.muted = !_audio.muted);
              if (!_audio.muted) _audio.play('click');
            },
          ),
          IconButton(
            icon: const Icon(Icons.info_outline_rounded),
            tooltip: 'About ByteSweeper',
            onPressed: _showAbout,
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Column(
            children: [
              // HUD Bar
              AnimatedBuilder(
                animation: _hitController,
                builder: (context, child) {
                  final flash = sin(_hitController.value * pi);
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.error.withValues(alpha: 0.18 * flash),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: child,
                  );
                },
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        shieldsStr,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(width: 8),
                      const Text('|'),
                      const SizedBox(width: 8),
                      Text(
                        '$_energy⚡',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(width: 8),
                      const Text('|'),
                      const SizedBox(width: 8),
                      Text(
                        '👾 $_remainingGlitches',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(width: 8),
                      const Text('|'),
                      const SizedBox(width: 8),
                      ValueListenableBuilder<int>(
                        valueListenable: _elapsedSeconds,
                        builder: (context, seconds, _) {
                          final urgent = _isBlitzMode && seconds <= 10;
                          return Text(
                            _isBlitzMode ? '⏱️ ${seconds}s' : '${seconds}s',
                            style: TextStyle(
                              fontWeight: urgent ? FontWeight.bold : null,
                              color: urgent
                                  ? scheme.error
                                  : scheme.onSurfaceVariant,
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),

              // Sector Selector Pill
              InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: _showSectorPicker,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        cfg.isDaily
                            ? Icons.calendar_today_rounded
                            : (cfg.isCustom
                                ? Icons.tag_rounded
                                : Icons.layers_rounded),
                        size: 16,
                        color: scheme.onSecondaryContainer,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          titleText,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSecondaryContainer,
                          ),
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.arrow_drop_down_rounded,
                        size: 20,
                        color: scheme.onSecondaryContainer,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),

              // Responsive Grid
              Expanded(
                child: Center(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      const spacing = 4.0;
                      const framePadding = 8.0;
                      const borderThickness = 1.0;
                      final maxBoardSide = min(
                        constraints.maxWidth,
                        constraints.maxHeight,
                      );
                      final usable = maxBoardSide -
                          (framePadding * 2) -
                          (borderThickness * 2);
                      final tileSize =
                          ((usable - spacing * (_cols - 1)) / _cols)
                              .clamp(18.0, 46.0);

                      final gridContent = Column(
                        mainAxisSize: MainAxisSize.min,
                        children: List.generate(_rows, (r) {
                          return Padding(
                            padding: EdgeInsets.only(
                              bottom: r == _rows - 1 ? 0 : spacing,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: List.generate(_cols, (c) {
                                return Padding(
                                  padding: EdgeInsets.only(
                                    right: c == _cols - 1 ? 0 : spacing,
                                  ),
                                  child: _buildTile(
                                    _tiles[r][_activeBoss == BossAnomaly.mirrorMatrix ? (_cols - 1 - c) : c],
                                    tileSize,
                                  ),
                                );
                              }),
                            ),
                          );
                        }),
                      );

                      return AnimatedBuilder(
                        animation: _hitController,
                        builder: (context, child) {
                          final t = _hitController.value;
                          final decay = 1.0 - t;
                          final shakeX = sin(t * 5 * pi) * 7.0 * decay;
                          final flash = sin(t * pi);
                          final borderColor = Color.lerp(
                                scheme.outlineVariant,
                                scheme.error,
                                flash,
                              ) ??
                              scheme.outlineVariant;

                          return Transform.translate(
                            offset: Offset(shakeX, 0),
                            child: RepaintBoundary(
                              child: Container(
                                padding: const EdgeInsets.all(framePadding),
                                decoration: BoxDecoration(
                                  color: Color.lerp(
                                    scheme.surfaceContainerLow,
                                    scheme.errorContainer,
                                    flash * 0.35,
                                  ),
                                  boxShadow: _showWinBurst
                                      ? [
                                          BoxShadow(
                                            color: scheme.primary.withValues(alpha: 0.35),
                                            blurRadius: 24,
                                            spreadRadius: 2,
                                          ),
                                        ]
                                      : (!_gameOver && _shields == 1
                                          ? [
                                              BoxShadow(
                                                color: scheme.error.withValues(alpha: 0.28),
                                                blurRadius: 16,
                                                spreadRadius: 1,
                                              ),
                                            ]
                                          : null),
                                  border: Border.all(
                                    color: borderColor,
                                    width: borderThickness,
                                  ),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 220),
                                  switchInCurve: Curves.easeOutCubic,
                                  switchOutCurve: Curves.easeInCubic,
                                  child: KeyedSubtree(
                                    key: ValueKey('board_${_boardSeed}_${_rows}_$_overclockWave'),
                                    child: child!,
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                        child: gridContent,
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Unified Single-Row Tactical Tool Deck
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<ActiveTool>(
                  showSelectedIcon: false,
                  emptySelectionAllowed: true,
                  selected: _activeTool == ActiveTool.none
                      ? <ActiveTool>{}
                      : <ActiveTool>{_activeTool},
                  onSelectionChanged: _gameOver
                      ? null
                      : (selection) {
                          if (selection.isEmpty) {
                            setState(() => _activeTool = ActiveTool.none);
                          } else {
                            _toggleTool(selection.first);
                          }
                        },
                  segments: [
                    const ButtonSegment<ActiveTool>(
                      value: ActiveTool.flag,
                      label: Text('🚩 Flag', maxLines: 1, softWrap: false),
                    ),
                    ButtonSegment<ActiveTool>(
                      value: ActiveTool.patch,
                      enabled: !_gameOver && _energy >= 2,
                      label: const Text('Patch 2⚡', maxLines: 1, softWrap: false),
                    ),
                    ButtonSegment<ActiveTool>(
                      value: ActiveTool.radar,
                      enabled: !_gameOver && _energy >= _radarCost,
                      label: Text('Radar $_radarCost⚡', maxLines: 1, softWrap: false),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),

              // Balanced Bottom Action Row (EMP / Retry / Next / Seed)
              Row(
                children: [
                  if (!_gameOver)
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: (!_firstClick && _energy >= _empCost)
                            ? _triggerEmpPulse
                            : null,
                        icon: const Icon(Icons.bolt_rounded, size: 18),
                        label: Text('EMP ($_empCost⚡)', maxLines: 1),
                      ),
                    ),
                  if (!_gameOver) const SizedBox(width: 8),
                  Expanded(
                    child: (_gameOver && !_levelCleared)
                        ? FilledButton.icon(
                            onPressed: _retryCurrentBoard,
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text('Retry Sector', maxLines: 1),
                          )
                        : OutlinedButton.icon(
                            onPressed: _retryCurrentBoard,
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text('Retry', maxLines: 1),
                          ),
                  ),
                  if (_levelCleared) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: FilledButton.icon(
                        onPressed: _advanceLevel,
                        icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                        label: Text(
                          cfg.isCustom
                              ? 'New Seed'
                              : (cfg.isDaily
                                  ? 'Sectors'
                                  : (cfg.isOverclock
                                      ? 'Wave ${_overclockWave + 1}'
                                      : (_levelIdx == 5
                                          ? 'Overclock'
                                          : 'Next Sector'))),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.outlined(
                      onPressed: _copyCurrentSeed,
                      tooltip: 'Copy Seed $_shareCode',
                      icon: const Icon(Icons.share_rounded, size: 18),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),

              // Status Feed & Footer
              Text(
                _statusFeed,
                textAlign: TextAlign.center,
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 4),
              Text(
                _flagFirstMode
                    ? 'Tap: Flag • Hold: Sweep • 🔒: 2-Tap Firewall • Faisal Almalahy'
                    : 'Tap: Sweep • Hold: Flag • 🔒: 2-Tap Firewall • Faisal Almalahy',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String label;
  final String value;

  const _StatCard({
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final width = (MediaQuery.of(context).size.width - 50) / 2;

    return Container(
      width: width,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: scheme.primary,
                ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
          ),
        ],
      ),
    );
  }
}
