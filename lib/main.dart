import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'firebase_options.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  FirebaseDatabase.instance.setPersistenceEnabled(true);
  await themeNotifier.load();
  await loadClockPrefs();
  runApp(const TimbreApp());
}

// ─── Theme (persisted in SharedPreferences) ───────────────────────────────────
class ThemeNotifier extends ChangeNotifier {
  bool _isDark = true;
  bool get isDark => _isDark;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _isDark = prefs.getBool('theme_dark') ?? true;
    notifyListeners();
  }

  Future<void> toggle() async {
    _isDark = !_isDark;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('theme_dark', _isDark);
  }
}

final themeNotifier = ThemeNotifier();

// ─── Brand colors (extracted from LOGO.png / NOMBRE.png gradient) ─────────────
const kBrandBlue = Color(0xFF2979FF);
const kBrandPurple = Color(0xFF7C3AED);
const kBrandGreen = Color(0xFF00C853); // estado "encendido"
const kBrandGrad = LinearGradient(
  colors: [kBrandBlue, kBrandPurple],
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
);

// ─── Auto-off duration (persisted in Firebase timbre/config) ──────────────────
final autoOffNotifier = ValueNotifier<int>(3);

// ─── Clock display preferences (persisted in SharedPreferences) ───────────────
final clockIs24h = ValueNotifier<bool>(true); // true=24h  false=12h AM/PM
final clockDateStyle = ValueNotifier<int>(0); // 0=largo  1=corto  2=compacto
final clockHourAdj = ValueNotifier<int>(
  0,
); // ±horas ajuste (soluciona UTC vs local)
final clockMinAdj = ValueNotifier<int>(0); // ±minutos ajuste adicional

Future<void> loadClockPrefs() async {
  final p = await SharedPreferences.getInstance();
  clockIs24h.value = p.getBool('clock_24h') ?? true;
  clockDateStyle.value = p.getInt('clock_date_style') ?? 0;
  clockHourAdj.value = p.getInt('clock_hour_adj') ?? 0;
  clockMinAdj.value = p.getInt('clock_min_adj') ?? 0;
}

Future<void> _saveClockPref({
  bool? is24h,
  int? dateStyle,
  int? hourAdj,
  int? minAdj,
}) async {
  final p = await SharedPreferences.getInstance();
  if (is24h != null) {
    clockIs24h.value = is24h;
    await p.setBool('clock_24h', is24h);
  }
  if (dateStyle != null) {
    clockDateStyle.value = dateStyle;
    await p.setInt('clock_date_style', dateStyle);
  }
  if (hourAdj != null) {
    clockHourAdj.value = hourAdj;
    await p.setInt('clock_hour_adj', hourAdj);
  }
  if (minAdj != null) {
    clockMinAdj.value = minAdj;
    await p.setInt('clock_min_adj', minAdj);
  }
}

// ─── Global navigator key (needed for overlay without BuildContext) ────────────
final navigatorKey = GlobalKey<NavigatorState>();

// ─── Top overlay notification system ─────────────────────────────────────────
enum NotifType { info, success, warning, error }

class AppNotif {
  static OverlayEntry? _current;

  static void show({
    required String message,
    NotifType type = NotifType.info,
    int seconds = 4,
  }) {
    final overlay = navigatorKey.currentState?.overlay;
    if (overlay == null) return;
    _dismiss();
    _current = OverlayEntry(
      builder: (_) => _NotifBanner(
        message: message,
        type: type,
        seconds: seconds,
        onDismiss: _dismiss,
      ),
    );
    overlay.insert(_current!);
  }

  static void _dismiss() {
    _current?.remove();
    _current = null;
  }
}

class _NotifBanner extends StatefulWidget {
  const _NotifBanner({
    required this.message,
    required this.type,
    required this.seconds,
    required this.onDismiss,
  });
  final String message;
  final NotifType type;
  final int seconds;
  final VoidCallback onDismiss;

  @override
  State<_NotifBanner> createState() => _NotifBannerState();
}

class _NotifBannerState extends State<_NotifBanner>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<Offset> _slide;
  late Animation<double> _fade;
  Timer? _autoTimer;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    _slide = Tween<Offset>(
      begin: const Offset(0, -1.4),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic));
    _fade = CurvedAnimation(parent: _ctrl, curve: Curves.easeOut);
    _ctrl.forward();
    _autoTimer = Timer(Duration(seconds: widget.seconds), _close);
  }

  Future<void> _close() async {
    if (!mounted) return;
    _autoTimer?.cancel();
    await _ctrl.reverse();
    widget.onDismiss();
  }

  @override
  void dispose() {
    _autoTimer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = themeNotifier.isDark;

    final Color bg;
    final Color accent;
    final IconData iconData;

    switch (widget.type) {
      case NotifType.error:
        bg = const Color(0xFF2A0A0A);
        accent = const Color(0xFFFF5252);
        iconData = Icons.error_rounded;
      case NotifType.success:
        bg = const Color(0xFF0A2A14);
        accent = const Color(0xFF69F0AE);
        iconData = Icons.check_circle_rounded;
      case NotifType.warning:
        bg = const Color(0xFF2A1A00);
        accent = const Color(0xFFFFD740);
        iconData = Icons.warning_amber_rounded;
      case NotifType.info:
        bg = dark ? const Color(0xFF1C1C1C) : Colors.white;
        accent = dark ? Colors.white : Colors.black;
        iconData = Icons.info_outline_rounded;
    }

    final textColor = widget.type == NotifType.info
        ? (dark ? Colors.white : Colors.black)
        : Colors.white;

    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SlideTransition(
        position: _slide,
        child: FadeTransition(
          opacity: _fade,
          child: Material(
            color: Colors.transparent,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: accent.withValues(alpha: 0.3)),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.35),
                        blurRadius: 24,
                        spreadRadius: 2,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Icon(iconData, color: accent, size: 22),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          widget.message,
                          style: TextStyle(
                            color: textColor,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            height: 1.35,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      GestureDetector(
                        onTap: _close,
                        child: Icon(
                          Icons.close_rounded,
                          color: textColor.withValues(alpha: 0.45),
                          size: 18,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ─── App ──────────────────────────────────────────────────────────────────────
class TimbreApp extends StatefulWidget {
  const TimbreApp({super.key});
  @override
  State<TimbreApp> createState() => _TimbreAppState();
}

class _TimbreAppState extends State<TimbreApp> {
  void _onTheme() => setState(() {});

  @override
  void initState() {
    super.initState();
    themeNotifier.addListener(_onTheme);
  }

  @override
  void dispose() {
    themeNotifier.removeListener(_onTheme);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Timbrô',
      debugShowCheckedModeBanner: false,
      navigatorKey: navigatorKey,
      themeMode: themeNotifier.isDark ? ThemeMode.dark : ThemeMode.light,
      theme: _buildTheme(Brightness.light),
      darkTheme: _buildTheme(Brightness.dark),
      home: const MainShell(),
    );
  }

  ThemeData _buildTheme(Brightness b) {
    final dark = b == Brightness.dark;
    return ThemeData(
      useMaterial3: true,
      brightness: b,
      scaffoldBackgroundColor: dark
          ? const Color(0xFF0D0D0D)
          : const Color(0xFFF5F5F5),
      colorScheme: ColorScheme(
        brightness: b,
        primary: dark ? Colors.white : Colors.black,
        onPrimary: dark ? Colors.black : Colors.white,
        secondary: dark ? const Color(0xFF1E1E1E) : const Color(0xFFE8E8E8),
        onSecondary: dark ? Colors.white : Colors.black,
        surface: dark ? const Color(0xFF161616) : Colors.white,
        onSurface: dark ? Colors.white : Colors.black,
        error: Colors.redAccent,
        onError: Colors.white,
      ),
    );
  }
}

// ─── Main Shell ───────────────────────────────────────────────────────────────
class MainShell extends StatefulWidget {
  const MainShell({super.key});
  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _idx = 0;
  void _onTheme() => setState(() {});

  @override
  void initState() {
    super.initState();
    themeNotifier.addListener(_onTheme);
  }

  @override
  void dispose() {
    themeNotifier.removeListener(_onTheme);
    super.dispose();
  }

  void _tap(int i) {
    if (_idx == i) return;
    HapticFeedback.lightImpact();
    setState(() => _idx = i);
  }

  @override
  Widget build(BuildContext context) {
    final dark = themeNotifier.isDark;
    return Scaffold(
      backgroundColor: dark ? const Color(0xFF0D0D0D) : const Color(0xFFF5F5F5),
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        transitionBuilder: (child, anim) => FadeTransition(
          opacity: anim,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.04),
              end: Offset.zero,
            ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOut)),
            child: child,
          ),
        ),
        child: KeyedSubtree(
          key: ValueKey(_idx),
          child: switch (_idx) {
            1 => const ConfigPage(),
            2 => const InfoPage(),
            _ => const TimbrePage(),
          },
        ),
      ),
      bottomNavigationBar: _BottomNav(idx: _idx, dark: dark, onTap: _tap),
    );
  }
}

// ─── Bottom Nav ───────────────────────────────────────────────────────────────
class _BottomNav extends StatelessWidget {
  const _BottomNav({
    required this.idx,
    required this.dark,
    required this.onTap,
  });
  final int idx;
  final bool dark;
  final void Function(int) onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF111111) : Colors.white,
        border: Border(
          top: BorderSide(
            color: dark
                ? Colors.white.withValues(alpha: 0.06)
                : Colors.black.withValues(alpha: 0.06),
          ),
        ),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _NavItem(
                icon: Icons.notifications_rounded,
                label: 'Timbre',
                selected: idx == 0,
                dark: dark,
                onTap: () => onTap(0),
              ),
              _NavItem(
                icon: Icons.settings_rounded,
                label: 'Config',
                selected: idx == 1,
                dark: dark,
                onTap: () => onTap(1),
              ),
              _NavItem(
                icon: Icons.info_outline_rounded,
                label: 'Info',
                selected: idx == 2,
                dark: dark,
                onTap: () => onTap(2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.dark,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final bool selected, dark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final inactive = dark
        ? Colors.white.withValues(alpha: 0.28)
        : Colors.black.withValues(alpha: 0.28);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
        decoration: BoxDecoration(
          gradient: selected
              ? LinearGradient(
                  colors: [
                    kBrandBlue.withValues(alpha: dark ? 0.18 : 0.12),
                    kBrandPurple.withValues(alpha: dark ? 0.15 : 0.10),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                )
              : null,
          color: selected ? null : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedScale(
              scale: selected ? 1.18 : 1.0,
              duration: const Duration(milliseconds: 350),
              curve: Curves.elasticOut,
              child: Icon(
                icon,
                color: selected ? kBrandBlue : inactive,
                size: 24,
              ),
            ),
            const SizedBox(height: 4),
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 250),
              style: TextStyle(
                color: selected ? kBrandBlue : inactive,
                fontSize: 11,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                letterSpacing: 0.4,
              ),
              child: Text(label),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Alarm model ──────────────────────────────────────────────────────────────
class Alarma {
  final String id;
  final String nombre;
  final int hora;
  final int minuto;
  final List<int> dias; // 1=Lun … 7=Dom
  final String? fecha; // "yyyy-MM-dd" opcional
  final bool activa;

  const Alarma({
    required this.id,
    required this.nombre,
    required this.hora,
    required this.minuto,
    required this.dias,
    this.fecha,
    this.activa = true,
  });

  Map<String, dynamic> toMap() => {
    'nombre': nombre,
    'hora': hora,
    'minuto': minuto,
    'dias': {for (var i = 0; i < dias.length; i++) '$i': dias[i]},
    'fecha': fecha,
    'activa': activa,
  };

  static Alarma? fromEntry(String id, Object? value) {
    if (value == null) return null;
    // Firebase puede devolver Map<Object?, Object?> — convertir siempre
    final m = Map<String, dynamic>.from(value as Map);
    final diasRaw = m['dias'];
    List<int> dias = [];
    if (diasRaw is Map) {
      // Firebase devolvió un Map (claves no consecutivas o con huecos)
      dias = Map<String, dynamic>.from(diasRaw)
          .values
          .map((v) => int.parse(v.toString()))
          .toList();
    } else if (diasRaw is List) {
      // Firebase convierte Map con claves "0","1",... en List automáticamente
      dias = diasRaw
          .where((v) => v != null)
          .map((v) => int.parse(v.toString()))
          .toList();
    }
    // Firebase puede devolver el string "null" en vez de null real
    final fechaRaw = m['fecha'];
    final fecha = (fechaRaw != null && fechaRaw.toString() != 'null')
        ? fechaRaw.toString()
        : null;
    return Alarma(
      id: id,
      nombre: m['nombre']?.toString() ?? '',
      hora: int.parse(m['hora'].toString()),
      minuto: int.parse(m['minuto'].toString()),
      dias: dias,
      fecha: fecha,
      activa: m['activa'] == true,
    );
  }
}

// ─── Timbre Page ──────────────────────────────────────────────────────────────
class TimbrePage extends StatefulWidget {
  const TimbrePage({super.key});
  @override
  State<TimbrePage> createState() => _TimbrePageState();
}

class _TimbrePageState extends State<TimbrePage> with TickerProviderStateMixin {
  // Firebase
  final _dbRef = FirebaseDatabase.instance.ref('timbre/estado');
  final _alarmasRef = FirebaseDatabase.instance.ref('timbre/alarmas');
  final _configRef = FirebaseDatabase.instance.ref('timbre/config');
  StreamSubscription? _estadoSub;
  StreamSubscription? _alarmasSub;
  StreamSubscription? _configSub;

  // Timbre state
  bool _encendido = false;
  bool _loading = false;
  Timer? _autoOffTimer;
  int _countdown = autoOffNotifier.value;
  Timer? _countdownTimer;

  // Clock
  DateTime _now = DateTime.now();
  Timer? _clockTimer;

  // Alarms
  List<Alarma> _alarmas = [];
  Timer? _alarmCheckTimer;
  final Set<String> _firedKeys = {};

  // Animations
  late AnimationController _pulseCtrl;
  late Animation<double> _pulseAnim;
  late AnimationController _rippleCtrl;
  late Animation<double> _rippleAnim;
  late AnimationController _particleCtrl;
  final List<_Particle> _particles = [];
  final Random _rng = Random();

  void _onTheme() => setState(() {});
  void _onClockPref() => setState(() {});

  @override
  void initState() {
    super.initState();
    themeNotifier.addListener(_onTheme);
    clockIs24h.addListener(_onClockPref);
    clockDateStyle.addListener(_onClockPref);
    clockHourAdj.addListener(_onClockPref);
    clockMinAdj.addListener(_onClockPref);

    // Animations
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 750),
    );
    _pulseAnim = Tween<double>(
      begin: 1.0,
      end: 1.1,
    ).animate(CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOut));

    _rippleCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    _rippleAnim = Tween<double>(
      begin: 0.9,
      end: 2.0,
    ).animate(CurvedAnimation(parent: _rippleCtrl, curve: Curves.easeOut));

    _particleCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 16),
    )..addListener(_tickParticles);

    // Clock
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });

    // Firebase listeners
    _estadoSub = _dbRef.onValue.listen((e) {
      if (!mounted) return;
      final isOn = e.snapshot.value == 1;
      setState(() => _encendido = isOn);
      isOn ? _startAnim() : _stopAnim();
    });

    _alarmasSub = _alarmasRef.onValue.listen((e) {
      if (!mounted) return;
      if (!e.snapshot.exists) {
        setState(() => _alarmas = []);
        return;
      }
      final lista = <Alarma>[];
      for (final child in e.snapshot.children) {
        try {
          final a = Alarma.fromEntry(child.key!, child.value);
          if (a != null) lista.add(a);
        } catch (_) {
          // nodo corrupto — saltar
        }
      }
      lista.sort(
        (a, b) => (a.hora * 60 + a.minuto).compareTo(b.hora * 60 + b.minuto),
      );
      if (mounted) setState(() => _alarmas = lista);
    });

    // Firebase config listener (auto-off duration + future settings)
    _configSub = _configRef.onValue.listen((e) {
      final data = e.snapshot.value;
      if (data is Map) {
        final secs = int.tryParse(data['tiempoApagado']?.toString() ?? '');
        if (secs != null && secs > 0) {
          autoOffNotifier.value = secs;
        }
      }
    });

    // Verificar alarmas cada 5 s para mayor precisión
    _checkAlarms();
    _alarmCheckTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _checkAlarms(),
    );
  }

  // ── Alarm checker ────────────────────────────────────────────────
  void _checkAlarms() {
    // Usa el mismo ajuste de zona horaria que muestra el reloj
    final now = DateTime.now().add(
      Duration(hours: clockHourAdj.value, minutes: clockMinAdj.value),
    );

    for (final a in _alarmas) {
      if (!a.activa) continue;

      // Comparar hora y minuto con el tiempo ajustado mostrado en pantalla
      if (a.hora != now.hour || a.minuto != now.minute) continue;

      // Clave única por alarma+minuto para no disparar dos veces
      final key =
          '${a.id}_'
          '${now.year}${now.month.toString().padLeft(2, '0')}'
          '${now.day.toString().padLeft(2, '0')}'
          '${now.hour.toString().padLeft(2, '0')}'
          '${now.minute.toString().padLeft(2, '0')}';
      if (_firedKeys.contains(key)) continue;

      // Construir fecha actual en formato yyyy-MM-dd
      final dateStr =
          '${now.year}-${now.month.toString().padLeft(2, '0')}'
          '-${now.day.toString().padLeft(2, '0')}';

      // ── Determinar si la alarma debe sonar ──
      bool shouldFire = false;

      if (a.fecha != null) {
        // Alarma de una sola vez: comparar fecha exacta
        shouldFire = a.fecha == dateStr;
      } else if (a.dias.isNotEmpty) {
        // Alarma recurrente: comparar día de la semana
        shouldFire = a.dias.contains(now.weekday);
      } else {
        // Sin fecha ni días: la hora y minuto ya coinciden, disparar
        shouldFire = true;
      }

      if (shouldFire) {
        _firedKeys.add(key);
        // Limpiar claves antiguas para evitar memory leak
        _firedKeys.removeWhere(
          (k) => !k.contains(
            '${now.year}${now.month.toString().padLeft(2, '0')}'
            '${now.day.toString().padLeft(2, '0')}'
            '${now.hour.toString().padLeft(2, '0')}',
          ),
        );
        _activateFromAlarm(a);

        // Si NO es alarma recurrente (no tiene días), desactivarla tras sonar
        // Esto cubre: alarmas con fecha y alarmas sin fecha ni días
        if (a.dias.isEmpty) {
          _alarmasRef.child(a.id).update({'activa': false});
        }
      }
    }
  }

  Future<void> _activateFromAlarm(Alarma alarma) async {
    if (_encendido) return;
    final secs = autoOffNotifier.value;
    try {
      await _dbRef.set(1);

      // Iniciar cuenta regresiva visual igual que cuando el usuario toca el botón
      _autoOffTimer?.cancel();
      _countdownTimer?.cancel();
      if (mounted) setState(() => _countdown = secs);
      _countdownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) {
          t.cancel();
          return;
        }
        setState(() => _countdown--);
        if (_countdown <= 0) t.cancel();
      });
      _autoOffTimer = Timer(
        Duration(seconds: secs),
        () async => await _dbRef.set(0),
      );

      final nombre = alarma.nombre.isNotEmpty ? alarma.nombre : 'Alarma';
      AppNotif.show(
        message: '🔔 $nombre activada — apagando en ${secs}s',
        type: NotifType.info,
        seconds: 5,
      );
    } catch (_) {
      AppNotif.show(
        message: 'Error al activar alarma. Verifica la conexión.',
        type: NotifType.error,
      );
    }
  }

  // ── Animations ───────────────────────────────────────────────────
  void _startAnim() {
    _pulseCtrl.repeat(reverse: true);
    _rippleCtrl.repeat();
    _particleCtrl.repeat();
  }

  void _stopAnim() {
    _pulseCtrl.stop();
    _pulseCtrl.reset();
    _rippleCtrl.stop();
    _rippleCtrl.reset();
    _particleCtrl.stop();
    setState(() => _particles.clear());
  }

  void _tickParticles() {
    if (!mounted) return;
    setState(() {
      for (final p in _particles) {
        p.x += p.vx;
        p.y += p.vy;
        p.vy += 0.06;
        p.opacity -= 0.01;
      }
      _particles.removeWhere((p) => p.opacity <= 0);
      if (_encendido && _particles.length < 18) {
        _particles.add(
          _Particle(
            x: 105 + _rng.nextDouble() * 40 - 20,
            y: 105 + _rng.nextDouble() * 40 - 20,
            vx: (_rng.nextDouble() - 0.5) * 2.5,
            vy: -_rng.nextDouble() * 3.5 - 0.5,
            radius: _rng.nextDouble() * 4 + 1.5,
            opacity: _rng.nextDouble() * 0.5 + 0.4,
          ),
        );
      }
    });
  }

  @override
  void dispose() {
    themeNotifier.removeListener(_onTheme);
    clockIs24h.removeListener(_onClockPref);
    clockDateStyle.removeListener(_onClockPref);
    clockHourAdj.removeListener(_onClockPref);
    clockMinAdj.removeListener(_onClockPref);
    _estadoSub?.cancel();
    _alarmasSub?.cancel();
    _configSub?.cancel();
    _autoOffTimer?.cancel();
    _countdownTimer?.cancel();
    _clockTimer?.cancel();
    _alarmCheckTimer?.cancel();
    _pulseCtrl.dispose();
    _rippleCtrl.dispose();
    _particleCtrl.dispose();
    super.dispose();
  }

  // ── Manual press ─────────────────────────────────────────────────
  Future<void> _pressTimbre() async {
    if (_loading || _encendido) return;
    HapticFeedback.heavyImpact();
    final secs = autoOffNotifier.value;
    setState(() {
      _loading = true;
      _countdown = secs;
    });
    _autoOffTimer?.cancel();
    _countdownTimer?.cancel();
    try {
      await _dbRef.set(1);
      _countdownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) {
          t.cancel();
          return;
        }
        setState(() => _countdown--);
        if (_countdown <= 0) t.cancel();
      });
      _autoOffTimer = Timer(
        Duration(seconds: secs),
        () async => await _dbRef.set(0),
      );
    } catch (e) {
      AppNotif.show(
        message: 'Error al activar el timbre: $e',
        type: NotifType.error,
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ── Alarm CRUD ───────────────────────────────────────────────────
  void _openAlarmForm([Alarma? a]) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AlarmFormSheet(
        dark: themeNotifier.isDark,
        alarma: a,
        onSave: (nueva) async {
          if (a == null) {
            // _alarmas ya está en memoria — sin petición de red extra
            final nums = _alarmas
                .map((al) => int.tryParse(al.id) ?? 0)
                .toList();
            final nextId = nums.isEmpty
                ? 1
                : nums.reduce((x, y) => x > y ? x : y) + 1;
            await _alarmasRef.child('$nextId').set(nueva.toMap());
          } else {
            await _alarmasRef.child(a.id).update(nueva.toMap());
          }
        },
        onDelete: a != null ? () => _deleteAlarm(a.id) : null,
      ),
    );
  }

  Future<void> _deleteAlarm(String id) => _alarmasRef.child(id).remove();

  Future<void> _toggleActiva(Alarma a) =>
      _alarmasRef.child(a.id).update({'activa': !a.activa});

  // ── Build ─────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final dark = themeNotifier.isDark;
    return SafeArea(
      child: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: _header(dark)),
          SliverToBoxAdapter(child: _clockCard(dark)),
          SliverToBoxAdapter(child: _buttonArea(dark)),
          SliverToBoxAdapter(child: _alarmasHeader(dark)),
          _alarmas.isEmpty
              ? SliverToBoxAdapter(child: _emptyAlarms(dark))
              : SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (_, i) => _AlarmCard(
                      alarma: _alarmas[i],
                      dark: dark,
                      onToggle: () => _toggleActiva(_alarmas[i]),
                      onEdit: () => _openAlarmForm(_alarmas[i]),
                      onDelete: () => _deleteAlarm(_alarmas[i].id),
                    ),
                    childCount: _alarmas.length,
                  ),
                ),
          const SliverToBoxAdapter(child: SizedBox(height: 16)),
        ],
      ),
    );
  }

  Widget _header(bool dark) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // LOGO + NOMBRE juntos
          Image.asset('images/LOGO.png', height: 50, fit: BoxFit.contain),
          const SizedBox(width: 10),
          Image.asset('images/NOMBRE.png', height: 44, fit: BoxFit.contain),
          const Spacer(),
          _StatusPill(encendido: _encendido, dark: dark),
        ],
      ),
    );
  }

  // ── Live clock card ───────────────────────────────────────────────
  Widget _clockCard(bool dark) {
    const diasAbrev = ['', 'LUN', 'MAR', 'MIÉ', 'JUE', 'VIE', 'SÁB', 'DOM'];
    const mesesLargo = [
      '',
      'Enero',
      'Febrero',
      'Marzo',
      'Abril',
      'Mayo',
      'Junio',
      'Julio',
      'Agosto',
      'Septiembre',
      'Octubre',
      'Noviembre',
      'Diciembre',
    ];
    const mesesCorto = [
      '',
      'Ene',
      'Feb',
      'Mar',
      'Abr',
      'May',
      'Jun',
      'Jul',
      'Ago',
      'Sep',
      'Oct',
      'Nov',
      'Dic',
    ];

    // Aplicar ajuste de zona horaria configurado por el usuario
    final adjusted = _now.add(
      Duration(hours: clockHourAdj.value, minutes: clockMinAdj.value),
    );

    // ── Time format ──────────────────────────
    final is24h = clockIs24h.value;
    final mm = adjusted.minute.toString().padLeft(2, '0');
    final ss = adjusted.second.toString().padLeft(2, '0');
    String hh;
    String ampm = '';
    if (is24h) {
      hh = adjusted.hour.toString().padLeft(2, '0');
    } else {
      int h = adjusted.hour % 12;
      if (h == 0) h = 12;
      hh = h.toString().padLeft(2, '0');
      ampm = adjusted.hour >= 12 ? 'PM' : 'AM';
    }

    // ── Date format ──────────────────────────
    final d = adjusted.day.toString().padLeft(2, '0');
    final mo = adjusted.month.toString().padLeft(2, '0');
    final diaAbrev = diasAbrev[adjusted.weekday];
    String dateStr;
    switch (clockDateStyle.value) {
      case 1:
        dateStr = '$d/$mo/${adjusted.year}';
      case 2:
        dateStr =
            '$diaAbrev ${adjusted.day} ${mesesCorto[adjusted.month]} ${adjusted.year}';
      default:
        dateStr =
            '${adjusted.day} de ${mesesLargo[adjusted.month]} de ${adjusted.year}';
    }

    final base = dark ? Colors.white : Colors.black;
    final sub = base.withValues(alpha: 0.38);

    return Container(
      margin: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      decoration: BoxDecoration(
        color: dark
            ? Colors.white.withValues(alpha: 0.04)
            : Colors.black.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: dark
              ? Colors.white.withValues(alpha: 0.07)
              : Colors.black.withValues(alpha: 0.05),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // ── Left: time + date ─────────────────────────
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '$hh:$mm',
                      style: TextStyle(
                        color: base,
                        fontSize: 38,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -2,
                        height: 1.0,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3, left: 4),
                      child: Text(
                        ':$ss',
                        style: TextStyle(
                          color: sub,
                          fontSize: 17,
                          fontWeight: FontWeight.w300,
                          height: 1.0,
                        ),
                      ),
                    ),
                    if (ampm.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4, left: 6),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: base.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            ampm,
                            style: TextStyle(
                              color: base,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(dateStr, style: TextStyle(color: sub, fontSize: 12)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          // ── Right: day badge ──────────────────────────
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: base,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              diaAbrev,
              style: TextStyle(
                color: dark ? Colors.black : Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buttonArea(bool dark) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        children: [
          SizedBox(
            width: 230,
            height: 230,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CustomPaint(
                  painter: _ParticlePainter(_particles, dark: dark),
                  size: const Size(230, 230),
                ),
                if (_encendido) ...[
                  _RippleRing(anim: _rippleAnim, dark: dark, delay: 0.0),
                  _RippleRing(anim: _rippleAnim, dark: dark, delay: 0.5),
                ],
                AnimatedBuilder(
                  animation: _pulseAnim,
                  builder: (_, child) => Transform.scale(
                    scale: _encendido ? _pulseAnim.value : 1.0,
                    child: child,
                  ),
                  child: _MainButton(
                    encendido: _encendido,
                    loading: _loading,
                    dark: dark,
                    onTap: _pressTimbre,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _CountdownWidget(
            encendido: _encendido,
            countdown: _countdown,
            dark: dark,
          ),
        ],
      ),
    );
  }

  Widget _alarmasHeader(bool dark) {
    final text = dark ? Colors.white : Colors.black;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 10),
      child: Row(
        children: [
          Text(
            'Alarmas',
            style: TextStyle(
              color: text,
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
          const Spacer(),
          GestureDetector(
            onTap: () => _openAlarmForm(),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                gradient: kBrandGrad,
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: kBrandBlue.withValues(alpha: 0.35),
                    blurRadius: 12,
                    spreadRadius: 0,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.add_rounded, size: 16, color: Colors.white),
                  const SizedBox(width: 4),
                  const Text(
                    'Agregar',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyAlarms(bool dark) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 26),
        decoration: BoxDecoration(
          color: dark
              ? Colors.white.withValues(alpha: 0.03)
              : Colors.black.withValues(alpha: 0.03),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: dark
                ? Colors.white.withValues(alpha: 0.06)
                : Colors.black.withValues(alpha: 0.05),
          ),
        ),
        child: Column(
          children: [
            Icon(
              Icons.alarm_off_rounded,
              size: 30,
              color: dark
                  ? Colors.white.withValues(alpha: 0.18)
                  : Colors.black.withValues(alpha: 0.18),
            ),
            const SizedBox(height: 8),
            Text(
              'Sin alarmas configuradas',
              style: TextStyle(
                color: dark
                    ? Colors.white.withValues(alpha: 0.28)
                    : Colors.black.withValues(alpha: 0.28),
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Alarm Card ───────────────────────────────────────────────────────────────
class _AlarmCard extends StatelessWidget {
  const _AlarmCard({
    required this.alarma,
    required this.dark,
    required this.onToggle,
    required this.onEdit,
    required this.onDelete,
  });

  final Alarma alarma;
  final bool dark;
  final VoidCallback onToggle, onEdit, onDelete;

  static const _d = ['', 'Lu', 'Ma', 'Mi', 'Ju', 'Vi', 'Sa', 'Do'];
  static const _m = [
    '',
    'Ene',
    'Feb',
    'Mar',
    'Abr',
    'May',
    'Jun',
    'Jul',
    'Ago',
    'Sep',
    'Oct',
    'Nov',
    'Dic',
  ];

  @override
  Widget build(BuildContext context) {
    final hh = alarma.hora.toString().padLeft(2, '0');
    final mm = alarma.minuto.toString().padLeft(2, '0');
    final dim = alarma.activa ? 1.0 : 0.38;
    final base = dark ? Colors.white : Colors.black;
    final cardBg = base.withValues(alpha: 0.04);
    final cardBorder = base.withValues(alpha: 0.07);
    final textMain = base.withValues(alpha: dim);
    final textSub = base.withValues(alpha: 0.3 * dim);

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 10),
      child: Dismissible(
        key: Key(alarma.id),
        direction: DismissDirection.endToStart,
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 20),
          decoration: BoxDecoration(
            color: Colors.red.shade900.withValues(alpha: 0.8),
            borderRadius: BorderRadius.circular(18),
          ),
          child: const Icon(
            Icons.delete_rounded,
            color: Colors.white,
            size: 22,
          ),
        ),
        onDismissed: (_) => onDelete(),
        child: GestureDetector(
          onTap: onEdit,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: cardBorder),
            ),
            child: Row(
              children: [
                // Time + days
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (alarma.nombre.isNotEmpty) ...[
                        Text(
                          alarma.nombre,
                          style: TextStyle(
                            color: textSub.withValues(alpha: 0.55),
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.5,
                          ),
                        ),
                        const SizedBox(height: 2),
                      ],
                      Text(
                        '$hh:$mm',
                        style: TextStyle(
                          color: textMain,
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          // Days row
                          if (alarma.dias.isNotEmpty)
                            ...List.generate(7, (i) {
                              final active = alarma.dias.contains(i + 1);
                              return Padding(
                                padding: const EdgeInsets.only(right: 5),
                                child: Text(
                                  _d[i + 1],
                                  style: TextStyle(
                                    color: active ? textMain : textSub,
                                    fontSize: 11,
                                    fontWeight: active
                                        ? FontWeight.w700
                                        : FontWeight.w400,
                                  ),
                                ),
                              );
                            }),
                          // Fecha badge
                          if (alarma.fecha != null)
                            _fechaBadge(alarma.fecha!, textMain, base),
                        ],
                      ),
                    ],
                  ),
                ),
                // Toggle
                _MiniToggle(active: alarma.activa, dark: dark, onTap: onToggle),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _fechaBadge(String fecha, Color text, Color base) {
    final p = fecha.split('-');
    if (p.length < 3) return const SizedBox.shrink();
    final mo = int.tryParse(p[1]) ?? 0;
    return Container(
      margin: const EdgeInsets.only(left: 6),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: base.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        '${p[2]} ${_m[mo.clamp(1, 12)]}',
        style: TextStyle(
          color: text,
          fontSize: 10,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _MiniToggle extends StatelessWidget {
  const _MiniToggle({
    required this.active,
    required this.dark,
    required this.onTap,
  });
  final bool active, dark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final base = dark ? Colors.white : Colors.black;
    return GestureDetector(
      onTap: onTap,
      child: Stack(
        alignment: Alignment.center,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 280),
            width: 44,
            height: 26,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(13),
              gradient: active
                  ? const LinearGradient(
                      colors: [kBrandBlue, kBrandPurple],
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                    )
                  : null,
              color: active ? null : base.withValues(alpha: 0.14),
            ),
          ),
          AnimatedAlign(
            duration: const Duration(milliseconds: 280),
            alignment: active ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: 20,
              height: 20,
              margin: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: active ? Colors.white : base.withValues(alpha: 0.38),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Alarm Form Sheet ─────────────────────────────────────────────────────────
class AlarmFormSheet extends StatefulWidget {
  const AlarmFormSheet({
    super.key,
    required this.dark,
    this.alarma,
    required this.onSave,
    this.onDelete,
  });
  final bool dark;
  final Alarma? alarma;
  final Future<void> Function(Alarma) onSave;
  final VoidCallback? onDelete;

  @override
  State<AlarmFormSheet> createState() => _AlarmFormSheetState();
}

class _AlarmFormSheetState extends State<AlarmFormSheet> {
  late int _hora;
  late int _min;
  late List<int> _dias;
  late bool _useFecha;
  late DateTime _fecha;
  bool _saving = false;
  bool _deleting = false;

  late FixedExtentScrollController _horaCtrl;
  late FixedExtentScrollController _minCtrl;
  late TextEditingController _nombreCtrl;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _hora = widget.alarma?.hora ?? now.hour;
    _min = widget.alarma?.minuto ?? now.minute;
    _dias = List.from(widget.alarma?.dias ?? []);
    _useFecha = widget.alarma?.fecha != null;
    _fecha = widget.alarma?.fecha != null
        ? DateTime.parse(widget.alarma!.fecha!)
        : now;
    _nombreCtrl = TextEditingController(text: widget.alarma?.nombre ?? '');
    _horaCtrl = FixedExtentScrollController(initialItem: _hora);
    _minCtrl = FixedExtentScrollController(initialItem: _min);
  }

  @override
  void dispose() {
    _horaCtrl.dispose();
    _minCtrl.dispose();
    _nombreCtrl.dispose();
    super.dispose();
  }

  void _toggleDay(int d) => setState(() {
    _dias.contains(d) ? _dias.remove(d) : _dias.add(d);
  });

  /// Calcula el próximo día especificado desde hoy
  /// Si hoy es ese día y la hora de alarma aún no pasó, usa hoy.
  DateTime _getNextDateForDay(int dayOfWeek) {
    final now = DateTime.now();
    int daysUntil = dayOfWeek - now.weekday;
    if (daysUntil < 0) {
      daysUntil += 7;
    } else if (daysUntil == 0) {
      // Hoy es el día: solo usar hoy si la hora aún no ha pasado
      final alarmMinutes = _hora * 60 + _min;
      final nowMinutes = now.hour * 60 + now.minute;
      if (nowMinutes > alarmMinutes) {
        daysUntil = 7; // Ya pasó hoy, ir a la próxima semana
      }
      // Si nowMinutes <= alarmMinutes, daysUntil queda en 0 (hoy)
    }
    return now.add(Duration(days: daysUntil));
  }

  Future<void> _save() async {
    if (_dias.isEmpty && !_useFecha) {
      AppNotif.show(
        message:
            'Selecciona al menos un día de la semana o una fecha específica.',
        type: NotifType.warning,
      );
      return;
    }
    setState(() => _saving = true);
    final nombre = _nombreCtrl.text.trim();
    final a = Alarma(
      id: widget.alarma?.id ?? '',
      nombre: nombre,
      hora: _hora,
      minuto: _min,
      dias: List.from(_dias),
      fecha: _useFecha
          ? '${_fecha.year}-${_fecha.month.toString().padLeft(2, '0')}'
                '-${_fecha.day.toString().padLeft(2, '0')}'
          : null,
      activa: widget.alarma?.activa ?? true,
    );
    await widget.onSave(a);
    if (mounted) {
      Navigator.pop(context);
      AppNotif.show(
        message: widget.alarma == null
            ? 'Alarma "${nombre.isEmpty ? '${_hora.toString().padLeft(2, '0')}:${_min.toString().padLeft(2, '0')}' : nombre}" guardada'
            : 'Alarma actualizada correctamente',
        type: NotifType.success,
        seconds: 3,
      );
    }
  }

  Future<void> _confirmDelete() async {
    final dark = widget.dark;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: dark ? const Color(0xFF1C1C1C) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Eliminar alarma',
          style: TextStyle(
            color: dark ? Colors.white : Colors.black,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: Text(
          '¿Seguro que deseas eliminar esta alarma?',
          style: TextStyle(
            color: dark
                ? Colors.white.withValues(alpha: 0.55)
                : Colors.black.withValues(alpha: 0.55),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              'Cancelar',
              style: TextStyle(
                color: dark
                    ? Colors.white.withValues(alpha: 0.5)
                    : Colors.black.withValues(alpha: 0.5),
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Eliminar',
              style: TextStyle(
                color: Colors.redAccent,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
    if (confirm == true && mounted) {
      setState(() => _deleting = true);
      widget.onDelete?.call();
      Navigator.pop(context);
      AppNotif.show(
        message: 'Alarma eliminada',
        type: NotifType.error,
        seconds: 3,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = widget.dark;
    final bg = dark ? const Color(0xFF141414) : Colors.white;
    final text = dark ? Colors.white : Colors.black;
    final sub = dark
        ? Colors.white.withValues(alpha: 0.4)
        : Colors.black.withValues(alpha: 0.4);
    final border = dark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.07);

    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.only(
        bottom:
            MediaQuery.of(context).viewInsets.bottom +
            MediaQuery.of(context).padding.bottom +
            24,
        top: 12,
        left: 24,
        right: 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Handle
            Center(
              child: Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(bottom: 20),
                decoration: BoxDecoration(
                  color: dark
                      ? Colors.white.withValues(alpha: 0.14)
                      : Colors.black.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),

            // ── Header + delete button ──
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.alarma == null
                            ? 'Nueva Alarma'
                            : 'Editar Alarma',
                        style: TextStyle(
                          color: text,
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Configura hora, días y fecha opcional',
                        style: TextStyle(color: sub, fontSize: 13),
                      ),
                    ],
                  ),
                ),
                if (widget.onDelete != null)
                  GestureDetector(
                    onTap: _deleting ? null : _confirmDelete,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.red.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: Colors.red.withValues(alpha: 0.25),
                        ),
                      ),
                      child: _deleting
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.redAccent,
                              ),
                            )
                          : const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.delete_outline_rounded,
                                  color: Colors.redAccent,
                                  size: 16,
                                ),
                                SizedBox(width: 4),
                                Text(
                                  'Eliminar',
                                  style: TextStyle(
                                    color: Colors.redAccent,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 22),

            // ── Nombre ──
            Text(
              'NOMBRE',
              style: TextStyle(
                color: sub,
                fontSize: 11,
                letterSpacing: 1.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _nombreCtrl,
              style: TextStyle(color: text, fontSize: 15),
              cursorColor: text,
              decoration: InputDecoration(
                hintText: 'Ej: Salida del colegio',
                hintStyle: TextStyle(color: sub.withValues(alpha: 0.6)),
                filled: true,
                fillColor: dark
                    ? Colors.white.withValues(alpha: 0.05)
                    : Colors.black.withValues(alpha: 0.04),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: border),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: border),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(
                    color: text.withValues(alpha: 0.4),
                    width: 1.5,
                  ),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
              ),
            ),
            const SizedBox(height: 20),

            // ── Wheel pickers ──
            Text(
              'HORA',
              style: TextStyle(
                color: sub,
                fontSize: 11,
                letterSpacing: 1.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),

            Row(
              children: [
                Expanded(
                  child: _Wheel(
                    count: 24,
                    controller: _horaCtrl,
                    selected: _hora,
                    label: (i) => i.toString().padLeft(2, '0'),
                    dark: dark,
                    onChanged: (i) => setState(() => _hora = i),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Text(
                    ':',
                    style: TextStyle(
                      color: text,
                      fontSize: 34,
                      fontWeight: FontWeight.w300,
                    ),
                  ),
                ),
                Expanded(
                  child: _Wheel(
                    count: 60,
                    controller: _minCtrl,
                    selected: _min,
                    label: (i) => i.toString().padLeft(2, '0'),
                    dark: dark,
                    onChanged: (i) => setState(() => _min = i),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 22),

            // ── Days ──
            Text(
              'DIAS DE LA SEMANA (Recurrente)',
              style: TextStyle(
                color: sub,
                fontSize: 11,
                letterSpacing: 1.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Se ejecutará cada semana en los días seleccionados',
              style: TextStyle(color: sub, fontSize: 11),
            ),
            const SizedBox(height: 10),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (int d = 1; d <= 7; d++)
                  _DayChip(
                    label: ['Lu', 'Ma', 'Mi', 'Ju', 'Vi', 'Sa', 'Do'][d - 1],
                    selected: _dias.contains(d),
                    dark: dark,
                    onTap: () => _toggleDay(d),
                  ),
              ],
            ),

            const SizedBox(height: 22),

            // ── Optional date ──
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Una sola vez (opcional)',
                        style: TextStyle(
                          color: text,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        'Se ejecutará solo en la fecha especificada',
                        style: TextStyle(color: sub, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                _MiniToggle(
                  active: _useFecha,
                  dark: dark,
                  onTap: () {
                    setState(() {
                      _useFecha = !_useFecha;
                      // Si activa "Una sola vez" y tiene exactamente un día seleccionado,
                      // establece automáticamente la fecha al próximo ese día
                      if (_useFecha && _dias.length == 1) {
                        _fecha = _getNextDateForDay(_dias[0]);
                      }
                    });
                  },
                ),
              ],
            ),

            AnimatedSize(
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeInOut,
              child: _useFecha
                  ? Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: GestureDetector(
                        onTap: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: _fecha,
                            firstDate: DateTime(2020),
                            lastDate: DateTime.now().add(
                              const Duration(days: 730),
                            ),
                            builder: (ctx, child) => Theme(
                              data: ThemeData(
                                brightness: dark
                                    ? Brightness.dark
                                    : Brightness.light,
                                colorScheme: ColorScheme(
                                  brightness: dark
                                      ? Brightness.dark
                                      : Brightness.light,
                                  primary: dark ? Colors.white : Colors.black,
                                  onPrimary: dark ? Colors.black : Colors.white,
                                  secondary: dark ? Colors.white : Colors.black,
                                  onSecondary: dark
                                      ? Colors.black
                                      : Colors.white,
                                  surface: dark
                                      ? const Color(0xFF1E1E1E)
                                      : Colors.white,
                                  onSurface: dark ? Colors.white : Colors.black,
                                  error: Colors.red,
                                  onError: Colors.white,
                                ),
                              ),
                              child: child!,
                            ),
                          );
                          if (picked != null) {
                            setState(() => _fecha = picked);
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                          decoration: BoxDecoration(
                            color: dark
                                ? Colors.white.withValues(alpha: 0.05)
                                : Colors.black.withValues(alpha: 0.04),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: border),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.calendar_month_rounded,
                                size: 18,
                                color: text,
                              ),
                              const SizedBox(width: 10),
                              Text(
                                '${_fecha.day.toString().padLeft(2, '0')} / '
                                '${_fecha.month.toString().padLeft(2, '0')} / '
                                '${_fecha.year}',
                                style: TextStyle(
                                  color: text,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),

            const SizedBox(height: 28),

            // ── Save button ──
            SizedBox(
              width: double.infinity,
              child: GestureDetector(
                onTap: _saving ? null : _save,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  decoration: BoxDecoration(
                    color: dark ? Colors.white : Colors.black,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Center(
                    child: _saving
                        ? SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: dark ? Colors.black : Colors.white,
                            ),
                          )
                        : Text(
                            'Guardar alarma',
                            style: TextStyle(
                              color: dark ? Colors.black : Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Scroll wheel picker ──────────────────────────────────────────────────────
class _Wheel extends StatelessWidget {
  const _Wheel({
    required this.count,
    required this.controller,
    required this.selected,
    required this.label,
    required this.dark,
    required this.onChanged,
  });

  final int count, selected;
  final FixedExtentScrollController controller;
  final String Function(int) label;
  final bool dark;
  final void Function(int) onChanged;

  @override
  Widget build(BuildContext context) {
    final text = dark ? Colors.white : Colors.black;
    final faded = text.withValues(alpha: 0.18);
    final mid = text.withValues(alpha: 0.5);

    return SizedBox(
      height: 150,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Selection indicator
          Container(
            height: 44,
            margin: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              color: dark
                  ? Colors.white.withValues(alpha: 0.07)
                  : Colors.black.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          ListWheelScrollView.useDelegate(
            controller: controller,
            itemExtent: 44,
            perspective: 0.004,
            diameterRatio: 2.0,
            physics: const FixedExtentScrollPhysics(),
            onSelectedItemChanged: onChanged,
            childDelegate: ListWheelChildBuilderDelegate(
              childCount: count,
              builder: (_, i) => Center(
                child: Text(
                  label(i),
                  style: TextStyle(
                    color: i == selected
                        ? text
                        : (i == selected - 1 || i == selected + 1
                              ? mid
                              : faded),
                    fontSize: i == selected ? 26 : 20,
                    fontWeight: i == selected
                        ? FontWeight.w800
                        : FontWeight.w300,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Day chip ─────────────────────────────────────────────────────────────────
class _DayChip extends StatelessWidget {
  const _DayChip({
    required this.label,
    required this.selected,
    required this.dark,
    required this.onTap,
  });
  final String label;
  final bool selected, dark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final base = dark ? Colors.white : Colors.black;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: selected ? base : base.withValues(alpha: 0.07),
          border: Border.all(
            color: base.withValues(alpha: selected ? 1.0 : 0.12),
          ),
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              color: selected
                  ? (dark ? Colors.black : Colors.white)
                  : base.withValues(alpha: 0.45),
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

// ─── Config Page ──────────────────────────────────────────────────────────────
class ConfigPage extends StatefulWidget {
  const ConfigPage({super.key});
  @override
  State<ConfigPage> createState() => _ConfigPageState();
}

class _ConfigPageState extends State<ConfigPage> {
  final _configRef = FirebaseDatabase.instance.ref('timbre/config');

  void _rebuild() => setState(() {});

  @override
  void initState() {
    super.initState();
    themeNotifier.addListener(_rebuild);
    autoOffNotifier.addListener(_rebuild);
    clockIs24h.addListener(_rebuild);
    clockDateStyle.addListener(_rebuild);
    clockHourAdj.addListener(_rebuild);
    clockMinAdj.addListener(_rebuild);
  }

  @override
  void dispose() {
    themeNotifier.removeListener(_rebuild);
    autoOffNotifier.removeListener(_rebuild);
    clockIs24h.removeListener(_rebuild);
    clockDateStyle.removeListener(_rebuild);
    clockHourAdj.removeListener(_rebuild);
    clockMinAdj.removeListener(_rebuild);
    super.dispose();
  }

  Future<void> _setAutoOff(int secs) async {
    autoOffNotifier.value = secs;
    await _configRef.update({'tiempoApagado': secs});
  }

  @override
  Widget build(BuildContext context) {
    final dark = themeNotifier.isDark;
    final text = dark ? Colors.white : Colors.black;
    final sub = dark
        ? Colors.white.withValues(alpha: 0.4)
        : Colors.black.withValues(alpha: 0.4);
    final cardBg = dark
        ? Colors.white.withValues(alpha: 0.04)
        : Colors.black.withValues(alpha: 0.04);
    final cardBorder = dark
        ? Colors.white.withValues(alpha: 0.07)
        : Colors.black.withValues(alpha: 0.06);

    return SafeArea(
      child: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Configuración',
              style: TextStyle(
                color: text,
                fontSize: 32,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
              ),
            ),
            Text(
              'Ajustes de la app',
              style: TextStyle(color: sub, fontSize: 16),
            ),
            const SizedBox(height: 28),

            // ── Apariencia ───────────────────────────────
            _SectionLabel(label: 'APARIENCIA', dark: dark),
            const SizedBox(height: 8),
            _ConfigCard(
              dark: dark,
              cardBg: cardBg,
              cardBorder: cardBorder,
              icon: dark ? Icons.wb_sunny_rounded : Icons.nightlight_round,
              title: 'Tema',
              subtitle: dark ? 'Modo oscuro activo' : 'Modo claro activo',
              trailing: _MiniToggle(
                active: dark,
                dark: dark,
                onTap: themeNotifier.toggle,
              ),
            ),
            const SizedBox(height: 10),

            // ── Reloj ────────────────────────────────────
            _SectionLabel(label: 'RELOJ', dark: dark),
            const SizedBox(height: 8),
            _ConfigCard(
              dark: dark,
              cardBg: cardBg,
              cardBorder: cardBorder,
              icon: Icons.access_time_rounded,
              title: 'Formato de hora',
              subtitle: clockIs24h.value
                  ? '24 horas (04:12)'
                  : '12 horas (4:12 AM/PM)',
              trailing: _OptionSelector(
                options: const ['24h', '12h'],
                selectedIndex: clockIs24h.value ? 0 : 1,
                dark: dark,
                onSelected: (i) => _saveClockPref(is24h: i == 0),
              ),
            ),
            const SizedBox(height: 10),
            _ConfigCard(
              dark: dark,
              cardBg: cardBg,
              cardBorder: cardBorder,
              icon: Icons.calendar_month_rounded,
              title: 'Formato de fecha',
              subtitle: _dateStyleLabel(clockDateStyle.value),
              trailing: _OptionSelector(
                options: const ['Largo', 'Corto', 'Compacto'],
                selectedIndex: clockDateStyle.value,
                dark: dark,
                onSelected: (i) => _saveClockPref(dateStyle: i),
              ),
            ),
            const SizedBox(height: 10),
            _TimeAdjustCard(dark: dark, cardBg: cardBg, cardBorder: cardBorder),
            const SizedBox(height: 10),

            // ── Timbre ───────────────────────────────────
            _SectionLabel(label: 'TIMBRE', dark: dark),
            const SizedBox(height: 8),
            _ConfigCard(
              dark: dark,
              cardBg: cardBg,
              cardBorder: cardBorder,
              icon: Icons.timer_outlined,
              title: 'Apagado automático',
              subtitle: 'Duración antes de apagarse',
              trailing: _DurationSelector(
                selected: autoOffNotifier.value,
                dark: dark,
                onSelected: _setAutoOff,
              ),
            ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }

  String _dateStyleLabel(int style) {
    switch (style) {
      case 1:
        return 'Corto (03/06/2026)';
      case 2:
        return 'Compacto (MIÉ 3 Jun 2026)';
      default:
        return 'Largo (3 de Junio de 2026)';
    }
  }
}

class _ConfigCard extends StatelessWidget {
  const _ConfigCard({
    required this.dark,
    required this.cardBg,
    required this.cardBorder,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.trailing,
  });
  final bool dark;
  final Color cardBg, cardBorder;
  final IconData icon;
  final String title, subtitle;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    final text = dark ? Colors.white : Colors.black;
    final sub = dark
        ? Colors.white.withValues(alpha: 0.4)
        : Colors.black.withValues(alpha: 0.4);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: cardBorder),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: dark
                  ? Colors.white.withValues(alpha: 0.07)
                  : Colors.black.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: text),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: text,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(subtitle, style: TextStyle(color: sub, fontSize: 12)),
              ],
            ),
          ),
          trailing,
        ],
      ),
    );
  }
}

// ─── Time adjust card ─────────────────────────────────────────────────────────
class _TimeAdjustCard extends StatelessWidget {
  const _TimeAdjustCard({
    required this.dark,
    required this.cardBg,
    required this.cardBorder,
  });
  final bool dark;
  final Color cardBg, cardBorder;

  String get _preview {
    final now = DateTime.now().add(
      Duration(hours: clockHourAdj.value, minutes: clockMinAdj.value),
    );
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    final h = clockHourAdj.value;
    final m = clockMinAdj.value;
    final sign = (h > 0 || (h == 0 && m > 0)) ? '+' : '';
    final adj = (h == 0 && m == 0) ? 'sin ajuste' : '$sign${h}h ${m.abs()}min';
    return '$hh:$mm  ($adj)';
  }

  @override
  Widget build(BuildContext context) {
    final base = dark ? Colors.white : Colors.black;
    final sub = base.withValues(alpha: 0.4);

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header row
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: base.withValues(alpha: 0.07),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.tune_rounded, size: 18, color: base),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Ajuste de hora',
                      style: TextStyle(
                        color: base,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      'Corrige diferencia con la hora real',
                      style: TextStyle(color: sub, fontSize: 12),
                    ),
                  ],
                ),
              ),
              // Reset button
              if (clockHourAdj.value != 0 || clockMinAdj.value != 0)
                GestureDetector(
                  onTap: () => _saveClockPref(hourAdj: 0, minAdj: 0),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.red.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: Colors.red.withValues(alpha: 0.25),
                      ),
                    ),
                    child: const Text(
                      'Restablecer',
                      style: TextStyle(
                        color: Colors.redAccent,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
            ],
          ),

          const SizedBox(height: 14),

          // Hora adjustment row
          Row(
            children: [
              Text('Horas', style: TextStyle(color: sub, fontSize: 12)),
              const Spacer(),
              _AdjBtn(
                icon: Icons.remove_rounded,
                dark: dark,
                onTap: () => _saveClockPref(hourAdj: clockHourAdj.value - 1),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 44,
                child: Text(
                  '${clockHourAdj.value > 0 ? '+' : ''}${clockHourAdj.value}h',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: base,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _AdjBtn(
                icon: Icons.add_rounded,
                dark: dark,
                onTap: () => _saveClockPref(hourAdj: clockHourAdj.value + 1),
              ),
            ],
          ),

          const SizedBox(height: 10),

          // Minutos adjustment row
          Row(
            children: [
              Text('Minutos', style: TextStyle(color: sub, fontSize: 12)),
              const Spacer(),
              _AdjBtn(
                icon: Icons.remove_rounded,
                dark: dark,
                onTap: () => _saveClockPref(minAdj: clockMinAdj.value - 1),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 44,
                child: Text(
                  '${clockMinAdj.value > 0 ? '+' : ''}${clockMinAdj.value}min',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: base,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _AdjBtn(
                icon: Icons.add_rounded,
                dark: dark,
                onTap: () => _saveClockPref(minAdj: clockMinAdj.value + 1),
              ),
            ],
          ),

          const SizedBox(height: 14),

          // Preview
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: base.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(Icons.preview_rounded, size: 14, color: sub),
                const SizedBox(width: 8),
                Text(
                  'Vista previa: ',
                  style: TextStyle(color: sub, fontSize: 12),
                ),
                Text(
                  _preview,
                  style: TextStyle(
                    color: base,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AdjBtn extends StatelessWidget {
  const _AdjBtn({required this.icon, required this.dark, required this.onTap});
  final IconData icon;
  final bool dark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final base = dark ? Colors.white : Colors.black;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: base.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: base.withValues(alpha: 0.12)),
        ),
        child: Icon(icon, size: 18, color: base),
      ),
    );
  }
}

// ─── Section label ────────────────────────────────────────────────────────────
class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.label, required this.dark});
  final String label;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: TextStyle(
        color: dark
            ? Colors.white.withValues(alpha: 0.3)
            : Colors.black.withValues(alpha: 0.3),
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.5,
      ),
    );
  }
}

// ─── Option selector (generic pill buttons) ───────────────────────────────────
class _OptionSelector extends StatelessWidget {
  const _OptionSelector({
    required this.options,
    required this.selectedIndex,
    required this.dark,
    required this.onSelected,
  });
  final List<String> options;
  final int selectedIndex;
  final bool dark;
  final void Function(int) onSelected;

  @override
  Widget build(BuildContext context) {
    final base = dark ? Colors.white : Colors.black;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(options.length, (i) {
        final active = selectedIndex == i;
        return GestureDetector(
          onTap: () => onSelected(i),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            margin: const EdgeInsets.only(left: 5),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(
              color: active ? base : base.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: active ? base : base.withValues(alpha: 0.12),
              ),
            ),
            child: Text(
              options[i],
              style: TextStyle(
                color: active
                    ? (dark ? Colors.black : Colors.white)
                    : base.withValues(alpha: 0.45),
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        );
      }),
    );
  }
}

// ─── Duration selector ────────────────────────────────────────────────────────
class _DurationSelector extends StatelessWidget {
  const _DurationSelector({
    required this.selected,
    required this.dark,
    required this.onSelected,
  });
  final int selected;
  final bool dark;
  final void Function(int) onSelected;

  static const _options = [1, 2, 3, 4];

  @override
  Widget build(BuildContext context) {
    final base = dark ? Colors.white : Colors.black;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: _options.map((s) {
        final active = selected == s;
        return GestureDetector(
          onTap: () => onSelected(s),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            margin: const EdgeInsets.only(left: 5),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(
              color: active ? base : base.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: active ? base : base.withValues(alpha: 0.12),
              ),
            ),
            child: Text(
              '${s}s',
              style: TextStyle(
                color: active
                    ? (dark ? Colors.black : Colors.white)
                    : base.withValues(alpha: 0.45),
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}

// ─── Shared widgets ───────────────────────────────────────────────────────────
class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.encendido, required this.dark});
  final bool encendido, dark;
  @override
  Widget build(BuildContext context) {
    final base = dark ? Colors.white : Colors.black;
    return Stack(
      alignment: Alignment.center,
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 400),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            gradient: encendido
                ? const LinearGradient(
                    colors: [kBrandBlue, kBrandPurple],
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                  )
                : null,
            color: encendido ? null : base.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(50),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: encendido
                      ? Colors.white
                      : base.withValues(alpha: 0.28),
                ),
              ),
              const SizedBox(width: 7),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                child: Text(
                  encendido ? 'ON' : 'OFF',
                  key: ValueKey(encendido),
                  style: TextStyle(
                    color: encendido
                        ? Colors.white
                        : base.withValues(alpha: 0.32),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MainButton extends StatelessWidget {
  const _MainButton({
    required this.encendido,
    required this.loading,
    required this.dark,
    required this.onTap,
  });
  final bool encendido, loading, dark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final content = loading
        ? const CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5)
        : Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 380),
                transitionBuilder: (child, anim) => ScaleTransition(
                  scale: anim,
                  child: FadeTransition(opacity: anim, child: child),
                ),
                child: Icon(
                  encendido
                      ? Icons.notifications_active_rounded
                      : Icons.notifications_none_rounded,
                  key: ValueKey(encendido),
                  color: Colors.white,
                  size: 56,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                encendido ? 'ENCENDIDO' : 'ACTIVAR',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 2.5,
                ),
              ),
            ],
          );

    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 184,
        height: 184,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Capa de sombra/glow animada
            AnimatedContainer(
              duration: const Duration(milliseconds: 500),
              width: 184,
              height: 184,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: encendido
                    ? [
                        BoxShadow(
                          color: kBrandGreen.withValues(alpha: 0.55),
                          blurRadius: 55,
                          spreadRadius: 10,
                        ),
                      ]
                    : [
                        BoxShadow(
                          color: kBrandBlue.withValues(alpha: 0.50),
                          blurRadius: 38,
                          spreadRadius: 6,
                        ),
                      ],
              ),
            ),
            // Gradiente de marca (visible cuando apagado)
            AnimatedOpacity(
              opacity: encendido ? 0.0 : 1.0,
              duration: const Duration(milliseconds: 450),
              child: Container(
                width: 184,
                height: 184,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: kBrandGrad,
                ),
              ),
            ),
            // Verde encendido
            AnimatedOpacity(
              opacity: encendido ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 450),
              child: Container(
                width: 184,
                height: 184,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: kBrandGreen,
                ),
              ),
            ),
            // Contenido
            content,
          ],
        ),
      ),
    );
  }
}

class _CountdownWidget extends StatelessWidget {
  const _CountdownWidget({
    required this.encendido,
    required this.countdown,
    required this.dark,
  });
  final bool encendido;
  final int countdown;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final sub = dark
        ? Colors.white.withValues(alpha: 0.35)
        : Colors.black.withValues(alpha: 0.35);
    final main = dark ? Colors.white : Colors.black;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 350),
      child: encendido
          ? Column(
              key: const ValueKey('on'),
              children: [
                Text('Apagando en', style: TextStyle(color: sub, fontSize: 13)),
                const SizedBox(height: 4),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  transitionBuilder: (child, anim) => ScaleTransition(
                    scale: Tween<double>(begin: 0.6, end: 1.0).animate(anim),
                    child: FadeTransition(opacity: anim, child: child),
                  ),
                  child: Text(
                    '$countdown',
                    key: ValueKey(countdown),
                    style: TextStyle(
                      color: main,
                      fontSize: 36,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            )
          : Text(
              'Toca para activar',
              key: const ValueKey('off'),
              style: TextStyle(color: sub, fontSize: 13),
            ),
    );
  }
}

class _RippleRing extends StatelessWidget {
  const _RippleRing({
    required this.anim,
    required this.dark,
    required this.delay,
  });
  final Animation<double> anim;
  final bool dark;
  final double delay;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: anim,
      builder: (_, child) {
        final p = ((anim.value - 0.9) / 1.1 + delay).clamp(0.0, 1.0);
        return Transform.scale(
          scale: 0.9 + p * 1.1,
          child: Container(
            width: 184,
            height: 184,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: (dark ? Colors.white : Colors.black).withValues(
                  alpha: (1.0 - p).clamp(0.0, 1.0) * 0.2,
                ),
                width: 2,
              ),
            ),
          ),
        );
      },
    );
  }
}

// ─── Info Page ────────────────────────────────────────────────────────────────
class InfoPage extends StatefulWidget {
  const InfoPage({super.key});
  @override
  State<InfoPage> createState() => _InfoPageState();
}

class _InfoPageState extends State<InfoPage> {
  void _rebuild() => setState(() {});

  @override
  void initState() {
    super.initState();
    themeNotifier.addListener(_rebuild);
  }

  @override
  void dispose() {
    themeNotifier.removeListener(_rebuild);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = themeNotifier.isDark;
    final bg = dark ? const Color(0xFF0D0D0D) : const Color(0xFFF5F5F5);
    final base = dark ? Colors.white : Colors.black;
    final sub = base.withValues(alpha: 0.4);
    final cardBg = dark
        ? Colors.white.withValues(alpha: 0.04)
        : Colors.black.withValues(alpha: 0.03);
    final cardBorder = dark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.07);

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 40),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Título ──────────────────────────────────
              Text(
                'Información',
                style: TextStyle(
                  color: base,
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                ),
              ),
              Text(
                'Acerca de la aplicación',
                style: TextStyle(color: sub, fontSize: 16),
              ),

              const SizedBox(height: 28),

              // ── App card (marca Timbrô) ───────────────────
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(24, 32, 24, 28),
                decoration: BoxDecoration(
                  color: dark ? const Color(0xFF111111) : Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: cardBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // Ícono LOGO
                    Image.asset(
                      'images/LOGO.png',
                      height: 120,
                      fit: BoxFit.contain,
                    ),
                    const SizedBox(height: 18),
                    Image.asset(
                      'images/NOMBRE.png',
                      height: 68,
                      fit: BoxFit.contain,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Versión 1.0.0',
                      style: TextStyle(color: sub, fontSize: 13),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 28),

              // ── Sección desarrolladores ──────────────────
              _InfoSectionLabel(label: 'DESARROLLADORES', dark: dark),
              const SizedBox(height: 10),

              _CreatorCard(
                dark: dark,
                cardBg: cardBg,
                cardBorder: cardBorder,
                nombre: 'Jhonaiver Gutierrez',
                rol: 'Ingeniero Electrónico',
                index: 1,
              ),
              const SizedBox(height: 10),
              _CreatorCard(
                dark: dark,
                cardBg: cardBg,
                cardBorder: cardBorder,
                nombre: 'Yancarlos Contreras',
                rol: 'Ingeniero Electrónico',
                index: 2,
              ),
              const SizedBox(height: 10),
              _CreatorCard(
                dark: dark,
                cardBg: cardBg,
                cardBorder: cardBorder,
                nombre: 'Oscar Mier',
                rol: 'Ingeniero Electrónico',
                index: 3,
              ),

              const SizedBox(height: 24),

              // ── Universidad ──────────────────────────────
              _InfoSectionLabel(label: 'INSTITUCIÓN', dark: dark),
              const SizedBox(height: 12),
              // Logo UPC encima del recuadro
              Center(
                child: Image.asset(
                  'images/UPC.png',
                  height: 64,
                  fit: BoxFit.contain,
                ),
              ),
              const SizedBox(height: 12),
              // Recuadro con ícono + texto
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: cardBorder),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: base.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: base.withValues(alpha: 0.12)),
                      ),
                      child: Icon(Icons.school_rounded, size: 22, color: base),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Universidad Popular del Cesar',
                            style: TextStyle(
                              color: base,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              height: 1.3,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Programa de Ingeniería Electrónica',
                            style: TextStyle(color: sub, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoSectionLabel extends StatelessWidget {
  const _InfoSectionLabel({required this.label, required this.dark});
  final String label;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: TextStyle(
        color: dark
            ? Colors.white.withValues(alpha: 0.3)
            : Colors.black.withValues(alpha: 0.3),
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.5,
      ),
    );
  }
}

class _CreatorCard extends StatelessWidget {
  const _CreatorCard({
    required this.dark,
    required this.cardBg,
    required this.cardBorder,
    required this.nombre,
    required this.rol,
    required this.index,
  });
  final bool dark;
  final Color cardBg, cardBorder;
  final String nombre, rol;
  final int index;

  @override
  Widget build(BuildContext context) {
    final base = dark ? Colors.white : Colors.black;
    final sub = base.withValues(alpha: 0.4);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: cardBorder),
      ),
      child: Row(
        children: [
          // Avatar con número
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(color: base, shape: BoxShape.circle),
            child: Center(
              child: Text(
                '$index',
                style: TextStyle(
                  color: dark ? Colors.black : Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  nombre,
                  style: TextStyle(
                    color: base,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(rol, style: TextStyle(color: sub, fontSize: 12)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Particles ────────────────────────────────────────────────────────────────
class _Particle {
  double x, y, vx, vy, radius, opacity;
  _Particle({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.radius,
    required this.opacity,
  });
}

class _ParticlePainter extends CustomPainter {
  final List<_Particle> particles;
  final bool dark;
  _ParticlePainter(this.particles, {required this.dark});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..style = PaintingStyle.fill;
    for (final p in particles) {
      paint.color = (dark ? Colors.white : Colors.black).withValues(
        alpha: p.opacity * 0.5,
      );
      canvas.drawCircle(Offset(p.x, p.y), p.radius, paint);
    }
  }

  @override
  bool shouldRepaint(_ParticlePainter old) => true;
}
