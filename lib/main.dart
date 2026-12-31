import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

const MethodChannel kCall = MethodChannel('com.qin.phonecall/telephony');
final String kPhoneKolSite = 'https://' + 'phonekol' + '.' + 'onrender' + '.com';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTouch;
  runApp(const PhoneCallApp());
}

String normalizePhone(String raw) {
  var s = raw.replaceAll(RegExp(r'[^\d+*#]'), '').trim();
  if (s.startsWith('+972')) {
    s = '0${s.substring(4)}';
  } else if (s.startsWith('972') && s.length >= 11) {
    s = '0${s.substring(3)}';
  }
  return s;
}

bool isEmergencyNumber(String raw) {
  final d = raw.replaceAll(RegExp(r'[^\d]'), '');
  return const {'100', '101', '102', '112', '1201'}.contains(d);
}

String fmtCallDuration(int sec) {
  if (sec <= 0) return '00:00';
  final h = sec ~/ 3600;
  final m = (sec % 3600) ~/ 60;
  final s = sec % 60;
  if (h > 0) {
    return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }
  return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
}

const Map<String, String> kT9Map = {
  'a': '2', 'b': '2', 'c': '2',
  'd': '3', 'e': '3', 'f': '3',
  'g': '4', 'h': '4', 'i': '4',
  'j': '5', 'k': '5', 'l': '5',
  'm': '6', 'n': '6', 'o': '6',
  'p': '7', 'q': '7', 'r': '7', 's': '7',
  't': '8', 'u': '8', 'v': '8',
  'w': '9', 'x': '9', 'y': '9', 'z': '9',
  'א': '2', 'ב': '2', 'ג': '2',
  'ד': '3', 'ה': '3', 'ו': '3',
  'ז': '4', 'ח': '4', 'ט': '4',
  'י': '5', 'כ': '5', 'ך': '5', 'ל': '5',
  'מ': '6', 'ם': '6', 'נ': '6', 'ן': '6', 'ס': '6',
  'ע': '7', 'פ': '7', 'ף': '7', 'צ': '7', 'ץ': '7',
  'ק': '8', 'ר': '8', 'ש': '8',
  'ת': '9',
};

String toT9Digits(String text) {
  final buf = StringBuffer();
  for (final rune in text.toLowerCase().runes) {
    final ch = String.fromCharCode(rune);
    if (kT9Map.containsKey(ch)) {
      buf.write(kT9Map[ch]);
    } else if (RegExp(r'\d').hasMatch(ch)) {
      buf.write(ch);
    }
  }
  return buf.toString();
}

Color avatarColorFor(String seed) {
  const palette = <Color>[
    Color(0xFF0284C7),
    Color(0xFF4F46E5),
    Color(0xFF0D9488),
    Color(0xFF7C3AED),
    Color(0xFF2563EB),
    Color(0xFF0891B2),
    Color(0xFF059669),
    Color(0xFFDB2777),
  ];
  if (seed.isEmpty) return palette.first;
  final sum = seed.runes.fold<int>(0, (acc, r) => acc + r);
  return palette[sum.abs() % palette.length];
}

String initialsFor(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.isEmpty) return '#';
  if (parts.length == 1) {
    return String.fromCharCode(parts.first.runes.first);
  }
  return '${String.fromCharCode(parts[0].runes.first)}${String.fromCharCode(parts[1].runes.first)}';
}

Uint8List? tryDecodeB64(dynamic raw) {
  final s = (raw ?? '').toString().trim();
  if (s.isEmpty) return null;
  try {
    return base64Decode(s);
  } catch (_) {
    return null;
  }
}

class PhoneCallApp extends StatelessWidget {
  const PhoneCallApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Phone Call',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF04070D),
        focusColor: Colors.transparent,
        highlightColor: Colors.transparent,
        hoverColor: Colors.transparent,
        splashColor: const Color(0x1838BDF8),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF38BDF8),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
      home: FocusTraversalGroup(
        policy: ReadingOrderTraversalPolicy(),
        child: const DialerHomePage(),
      ),
    );
  }
}

class _GlowFocus extends StatefulWidget {
  final Widget child;
  final VoidCallback onActivate;
  final VoidCallback? onLongActivate;
  final double radius;
  final EdgeInsetsGeometry? margin;

  const _GlowFocus({
    required this.child,
    required this.onActivate,
    this.onLongActivate,
    this.radius = 16,
    this.margin,
  });

  @override
  State<_GlowFocus> createState() => _GlowFocusState();
}

class _GlowFocusState extends State<_GlowFocus> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      onFocusChange: (f) {
        if (_focused != f) setState(() => _focused = f);
      },
      onKeyEvent: (node, ev) {
        if (ev is KeyDownEvent &&
            (ev.logicalKey == LogicalKeyboardKey.enter ||
                ev.logicalKey == LogicalKeyboardKey.numpadEnter ||
                ev.logicalKey == LogicalKeyboardKey.select ||
                ev.logicalKey == LogicalKeyboardKey.space)) {
          widget.onActivate();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Container(
        margin: widget.margin,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(widget.radius),
          border: Border.all(
            color: _focused ? const Color(0xFF38BDF8) : Colors.transparent,
            width: _focused ? 2.0 : 0,
          ),
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(widget.radius),
          child: InkWell(
            focusColor: Colors.transparent,
            highlightColor: Colors.transparent,
            hoverColor: Colors.transparent,
            splashColor: const Color(0x1838BDF8),
            borderRadius: BorderRadius.circular(widget.radius),
            onTap: widget.onActivate,
            onLongPress: widget.onLongActivate,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

class ContactAvatar extends StatelessWidget {
  final String name;
  final Uint8List? photoBytes;
  final double size;

  const ContactAvatar({
    super.key,
    required this.name,
    this.photoBytes,
    this.size = 42,
  });

  @override
  Widget build(BuildContext context) {
    final tint = avatarColorFor(name);
    if (photoBytes != null && photoBytes!.isNotEmpty) {
      return ClipOval(
        child: Image.memory(
          photoBytes!,
          width: size,
          height: size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
        ),
      );
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [tint, Color.lerp(tint, const Color(0xFF04070D), 0.52)!],
        ),
        border: Border.all(color: const Color(0x38FFFFFF)),
      ),
      alignment: Alignment.center,
      child: Text(
        initialsFor(name),
        style: TextStyle(
          fontSize: size * 0.36,
          fontWeight: FontWeight.w900,
          color: Colors.white,
        ),
      ),
    );
  }
}

class PhoneKolCallBadge extends StatelessWidget {
  final double size;
  final bool active;

  const PhoneKolCallBadge({
    super.key,
    required this.size,
    required this.active,
  });

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: active
                ? const [Color(0xFF38BDF8), Color(0xFF1E3A8A)]
                : const [Color(0xFF1E293B), Color(0xFF0F172A)],
          ),
        ),
        padding: const EdgeInsets.all(2.2),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Container(
            color: const Color(0xFF060B16),
            child: CustomPaint(
              size: Size(size, size),
              painter: _PhoneKolCallLogoPainter(active: active),
            ),
          ),
        ),
      ),
    );
  }
}

class _PhoneKolCallLogoPainter extends CustomPainter {
  final bool active;
  _PhoneKolCallLogoPainter({required this.active});

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final s = size.width / 64.0;
    canvas.drawCircle(
      c,
      21 * s,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2 * s
        ..shader = const LinearGradient(
          colors: [Color(0xFF38BDF8), Color(0xFF818CF8)],
        ).createShader(Rect.fromCircle(center: c, radius: 21 * s)),
    );
    final grad = const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0xFF818CF8), Color(0xFF38BDF8)],
    ).createShader(Rect.fromCircle(center: c, radius: 16 * s));
    final muted = const LinearGradient(
      colors: [Color(0xFF64748B), Color(0xFF475569)],
    ).createShader(Rect.fromCircle(center: c, radius: 16 * s));
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.4 * s
      ..strokeCap = StrokeCap.round
      ..shader = active ? grad : muted;
    final arcRect = Rect.fromCenter(
      center: Offset(c.dx + 2.5 * s, c.dy - 1.5 * s),
      width: 15 * s,
      height: 15 * s,
    );
    canvas.drawArc(arcRect, 2.15, 2.35, false, p);

    final sidePaint = Paint()..shader = active ? grad : muted;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(c.dx - 12.2 * s, c.dy),
          width: 2.2 * s,
          height: 10.5 * s,
        ),
        Radius.circular(1.4 * s),
      ),
      sidePaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(c.dx + 12.6 * s, c.dy),
          width: 2.2 * s,
          height: 8.8 * s,
        ),
        Radius.circular(1.4 * s),
      ),
      sidePaint,
    );
  }

  @override
  bool shouldRepaint(covariant _PhoneKolCallLogoPainter old) =>
      old.active != active;
}

class DialerHomePage extends StatefulWidget {
  const DialerHomePage({super.key});

  @override
  State<DialerHomePage> createState() => _DialerHomePageState();
}

class _DialerHomePageState extends State<DialerHomePage> {
  final _contactSearchCtrl = TextEditingController();
  final _blockRuleCtrl = TextEditingController();

  static const _simLabels = <String, String>{
    'ask': 'שאל בכל שיחה',
    'sim1': 'סים 1 קבוע',
    'sim2': 'סים 2 קבוע',
  };

  static const _blockModeLabels = <String, String>{
    'reject': 'דחייה שקטה',
    'silence': 'השתקת צלצול בלבד',
  };

  static const _logFilterLabels = <String, String>{
    'all': 'הכול',
    'missed': 'שלא נענו',
    'incoming': 'נכנסות',
    'outgoing': 'יוצאות',
  };

  static const _groupChoices = <String>[
    'הכול',
    'מועדפים',
    'משפחה',
    'עבודה',
    'כולל',
  ];

  static const _keypad = <Map<String, String>>[
    {'d': '1', 'sub': 'תא קולי'},
    {'d': '2', 'sub': 'אבג ABC'},
    {'d': '3', 'sub': 'דהו DEF'},
    {'d': '4', 'sub': 'זחט GHI'},
    {'d': '5', 'sub': 'יכל JKL'},
    {'d': '6', 'sub': 'מנס MNO'},
    {'d': '7', 'sub': 'עפצ PQRS'},
    {'d': '8', 'sub': 'קרש TUV'},
    {'d': '9', 'sub': 'ת WXYZ'},
    {'d': '*', 'sub': ''},
    {'d': '0', 'sub': '+'},
    {'d': '#', 'sub': ''},
  ];

  SharedPreferences? _prefs;
  int _tab = 0;
  bool _inAboutSubpage = false;
  bool _inBlockSubpage = false;
  bool _loading = false;
  bool _isDefaultDialer = false;

  String _dial = '';
  String _contactQuery = '';
  String _selectedGroup = 'הכול';
  String _logFilter = 'all';
  String _simPref = 'ask';
  String _blockMode = 'reject';
  bool _blockHidden = false;
  bool _speakCaller = true;
  bool _pauseMusicOnCall = true;
  bool _externalLink = true;

  List<Map<String, dynamic>> _contacts = [];
  List<Map<String, dynamic>> _callLogs = [];
  Set<String> _favNumbers = {};
  List<String> _blockedRules = [];
  Map<String, String> _speedDial = {};
  Map<String, String> _contactSim = {};
  Map<String, String> _contactGroup = {};
  String _lastDialed = '';

  String _callState = 'idle';
  String _liveNumber = '';
  String _liveName = '';
  Uint8List? _livePhoto;
  int _liveDurationSec = 0;
  bool _muted = false;
  bool _speaker = false;
  bool _onHold = false;
  bool _showInCallPad = false;
  bool _hasWaitingCall = false;
  Timer? _callTicker;

  @override
  void initState() {
    super.initState();
    kCall.setMethodCallHandler((call) async {
      if (call.method == 'onRemoteCommand') {
        await _handleRemoteCommand((call.arguments ?? '').toString());
      } else if (call.method == 'onCallStateChanged') {
        final map = Map<String, dynamic>.from((call.arguments as Map?) ?? {});
        _applyLiveCallMap(map);
      }
    });
    _boot();
  }

  @override
  void dispose() {
    _callTicker?.cancel();
    _contactSearchCtrl.dispose();
    _blockRuleCtrl.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg, textDirection: TextDirection.rtl),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _boot() async {
    final p = await SharedPreferences.getInstance();
    _prefs = p;
    _simPref = p.getString('pc_sim') ?? 'ask';
    _blockMode = p.getString('pc_block_mode') ?? 'reject';
    _blockHidden = p.getBool('pc_block_hidden') ?? false;
    _speakCaller = p.getBool('pc_speak') ?? true;
    _pauseMusicOnCall = p.getBool('pc_pause_music') ?? true;
    _externalLink = p.getBool('pc_ext_link') ?? true;
    _lastDialed = p.getString('pc_last_dialed') ?? '';
    _favNumbers = (p.getStringList('pc_favs') ?? []).toSet();
    _blockedRules = p.getStringList('pc_blocked') ?? [];

    _speedDial = _decodeStringMap(p.getString('pc_speed_dial'));
    _contactSim = _decodeStringMap(p.getString('pc_contact_sim'));
    _contactGroup = _decodeStringMap(p.getString('pc_contact_group'));

    if (mounted) setState(() => _loading = true);
    await _syncNativeRules();
    await _refreshPhoneData();
    await _exportStateToLauncher();
  }

  Map<String, String> _decodeStringMap(String? raw) {
    final out = <String, String>{};
    if (raw == null || raw.isEmpty) return out;
    try {
      (jsonDecode(raw) as Map).forEach((k, v) {
        out[k.toString()] = v.toString();
      });
    } catch (_) {}
    return out;
  }

  Future<void> _syncNativeRules() async {
    try {
      final isDef = await kCall.invokeMethod<bool>('syncDialerConfig', {
        'blockedRules': _blockedRules,
        'blockHidden': _blockHidden,
        'blockMode': _blockMode,
        'speakCaller': _speakCaller,
        'pauseMusic': _pauseMusicOnCall,
        'externalLink': _externalLink,
      });
      if (isDef != null) _isDefaultDialer = isDef;
    } catch (_) {}
  }

  void _applyLiveCallMap(Map<String, dynamic> map) {
    final nextState = (map['state'] ?? 'idle').toString();
    final numStr = (map['number'] ?? '').toString();
    final contact = _findContactByNumber(numStr);
    final incomingName = (map['name'] ?? '').toString();
    final resolvedName = incomingName.isNotEmpty
        ? incomingName
        : ((contact?['name'] ?? '').toString().isNotEmpty
            ? (contact!['name'] ?? '').toString()
            : (numStr.isEmpty ? 'מספר חסוי' : numStr));
    final photo = tryDecodeB64(map['photoB64']) ??
        tryDecodeB64(contact?['photoB64']);

    _callTicker?.cancel();
    if (nextState == 'active') {
      _callTicker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted && _callState == 'active') {
          setState(() => _liveDurationSec++);
        }
      });
    } else if (nextState == 'idle') {
      _liveDurationSec = 0;
      _muted = false;
      _speaker = false;
      _onHold = false;
      _showInCallPad = false;
      unawaited(_refreshPhoneData());
    }

    if (mounted) {
      setState(() {
        _callState = nextState;
        _liveNumber = numStr;
        _liveName = resolvedName;
        _livePhoto = photo;
        _muted = map['muted'] == true ? true : _muted;
        _speaker = map['speaker'] == true ? true : _speaker;
        _onHold = nextState == 'holding';
        _hasWaitingCall = map['hasWaiting'] == true;
      });
    }
    unawaited(_exportStateToLauncher());
  }

  Future<void> _refreshPhoneData() async {
    try {
      final data =
          await kCall.invokeMapMethod<String, dynamic>('loadPhoneData');
      if (data != null) {
        final rawContacts = (data['contacts'] as List?) ?? [];
        final rawLogs = (data['logs'] as List?) ?? [];
        _contacts = rawContacts
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        _callLogs =
            rawLogs.map((e) => Map<String, dynamic>.from(e as Map)).toList();
        _isDefaultDialer = data['isDefaultDialer'] == true;
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Map<String, dynamic>? _findContactByNumber(String number) {
    final norm = normalizePhone(number);
    if (norm.isEmpty) return null;
    for (final c in _contacts) {
      if (normalizePhone((c['number'] ?? '').toString()) == norm) {
        return c;
      }
    }
    return null;
  }

  String _nameForNumber(String number) =>
      (_findContactByNumber(number)?['name'] ?? '').toString();

  int get _missedCount =>
      _callLogs.where((l) => (l['type'] ?? '').toString() == 'missed').length;

  Future<void> _exportStateToLauncher() async {
    try {
      await kCall.invokeMethod('exportState', {
        'callState': _callState,
        'callerName': _liveName,
        'callerNumber': _liveNumber,
        'missedCount': _missedCount,
        'lastDialed': _lastDialed,
        'lastDialedName': _nameForNumber(_lastDialed),
        'simPref': _simPref,
        'remoteLinked': _externalLink,
      });
    } catch (_) {}
  }

  Future<void> _placeCall(String rawNumber, {String? label}) async {
    final numClean = normalizePhone(rawNumber);
    if (numClean.isEmpty) {
      if (_lastDialed.isNotEmpty) {
        setState(() => _dial = _lastDialed);
        _toast('נטען המספר האחרון: $_lastDialed');
      }
      return;
    }
    final emergency = isEmergencyNumber(numClean);
    final contact = _findContactByNumber(numClean);
    final display = (label != null && label.trim().isNotEmpty)
        ? label.trim()
        : ((contact?['name'] ?? '').toString().isNotEmpty
            ? (contact!['name'] ?? '').toString()
            : numClean);
    final chosenSim = emergency ? 'ask' : (_contactSim[numClean] ?? _simPref);

    _lastDialed = numClean;
    await _prefs?.setString('pc_last_dialed', numClean);
    await _exportStateToLauncher();
    try {
      await kCall.invokeMethod('placeCall', {
        'number': numClean,
        'simPref': chosenSim,
        'emergency': emergency,
        'speak': (!emergency && _speakCaller) ? 'מחייג אל $display' : '',
      });
    } catch (_) {
      _toast('לא ניתן לבצע חיוג במכשיר זה');
    }
  }

  Future<void> _handleRemoteCommand(String raw) async {
    if (!_externalLink) return;
    final cmd = raw.trim();
    if (cmd.isEmpty) return;
    final low = cmd.toLowerCase();
    if (low == 'answer' || low.contains('ענה')) {
      await kCall.invokeMethod('callAction', {'action': 'answer'});
      return;
    }
    if (low == 'hangup' || low.contains('נתק')) {
      await kCall.invokeMethod('callAction', {'action': 'hangup'});
      return;
    }
    final digits = normalizePhone(cmd);
    if (digits.length >= 2 && RegExp(r'^[\d+*#]+$').hasMatch(digits)) {
      await _placeCall(digits);
      return;
    }
    for (final c in _contacts) {
      final name = (c['name'] ?? '').toString();
      if (name.toLowerCase().contains(low)) {
        await _placeCall((c['number'] ?? '').toString(), label: name);
        return;
      }
    }
    if (low.contains('אחרון') && _lastDialed.isNotEmpty) {
      await _placeCall(_lastDialed);
    } else if (low.contains('שלא נענו') || low.contains('מצב')) {
      await kCall.invokeMethod('speakText', {
        'text': _missedCount == 0
            ? 'אין שיחות שלא נענו'
            : 'יש $_missedCount שיחות שלא נענו',
      });
    }
  }
  Future<void> _pickOptionSheet<T>({
    required String title,
    required String subtitle,
    required List<MapEntry<T, String>> options,
    required T currentValue,
    required FutureOr<void> Function(T value) onSelected,
  }) async {
    final picked = await showModalBottomSheet<T>(
      context: context,
      backgroundColor: const Color(0xFF0B1222),
      isScrollControlled: true,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style:
                      const TextStyle(fontSize: 11.5, color: Color(0xFF94A3B8)),
                ),
                const SizedBox(height: 10),
                ...options.map((entry) {
                  final selected = entry.key == currentValue;
                  return _GlowFocus(
                    margin: const EdgeInsets.only(bottom: 7),
                    radius: 14,
                    onActivate: () => Navigator.pop(ctx, entry.key),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: selected
                            ? const Color(0x2838BDF8)
                            : const Color(0xB8111827),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: selected
                              ? const Color(0x8838BDF8)
                              : const Color(0x22FFFFFF),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              entry.value,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: selected
                                    ? FontWeight.w900
                                    : FontWeight.w600,
                                color: selected
                                    ? const Color(0xFF38BDF8)
                                    : const Color(0xFFE2E8F0),
                              ),
                            ),
                          ),
                          if (selected)
                            const Icon(Icons.check_rounded,
                                size: 18, color: Color(0xFF38BDF8)),
                        ],
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
        ),
      ),
    );
    if (picked != null) {
      await onSelected(picked);
      if (mounted) setState(() {});
    }
  }

  Widget _pill({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool active = false,
  }) {
    final color = active ? const Color(0xFF38BDF8) : const Color(0xFFCBD5E1);
    return _GlowFocus(
      radius: 14,
      onActivate: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: active ? const Color(0x2B38BDF8) : const Color(0xB8111827),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: active ? const Color(0x8838BDF8) : const Color(0x22FFFFFF),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _settingSelectRow({
    required IconData icon,
    required String title,
    required String subtitle,
    required String valueLabel,
    required VoidCallback onTap,
  }) {
    return _GlowFocus(
      margin: const EdgeInsets.only(bottom: 7),
      radius: 14,
      onActivate: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xB80D1321),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0x22FFFFFF)),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: const Color(0xFF38BDF8)),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w800),
                  ),
                  Text(
                    '$subtitle • $valueLabel',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF7DD3FC),
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_left_rounded, color: Color(0xFF94A3B8)),
          ],
        ),
      ),
    );
  }

  Widget _settingsCard(String header, List<Widget> children) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xB80B1222),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x22FFFFFF)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            header,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: Color(0xFF38BDF8),
            ),
          ),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    );
  }

  Future<void> _saveContactDialog({
    String initialName = '',
    String initialNumber = '',
    String initialNote = '',
  }) async {
    final nameCtrl = TextEditingController(text: initialName);
    final numCtrl = TextEditingController(text: initialNumber);
    final noteCtrl = TextEditingController(text: initialNote);
    var group = _contactGroup[normalizePhone(initialNumber)] ?? 'משפחה';
    var sim = _contactSim[normalizePhone(initialNumber)] ?? 'ask';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF0D1424),
            title: Text(initialNumber.isEmpty ? 'איש קשר חדש' : 'שמירה / עריכה'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      hintText: 'שם מלא',
                      filled: true,
                      fillColor: Color(0xFF060A14),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: numCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      hintText: 'מספר טלפון',
                      filled: true,
                      fillColor: Color(0xFF060A14),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: noteCtrl,
                    decoration: const InputDecoration(
                      hintText: 'הערה (אופציונלי)',
                      filled: true,
                      fillColor: Color(0xFF060A14),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: ['משפחה', 'עבודה', 'כולל']
                        .map((g) => _pill(
                              icon: Icons.label_outline_rounded,
                              label: g,
                              active: group == g,
                              onTap: () => setLocal(() => group = g),
                            ))
                        .toList(),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: _simLabels.entries
                        .map((e) => _pill(
                              icon: Icons.sim_card_rounded,
                              label: e.value,
                              active: sim == e.key,
                              onTap: () => setLocal(() => sim = e.key),
                            ))
                        .toList(),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('ביטול'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('שמור'),
              ),
            ],
          ),
        ),
      ),
    );
    final name = nameCtrl.text.trim();
    final number = normalizePhone(numCtrl.text);
    final note = noteCtrl.text.trim();
    nameCtrl.dispose();
    numCtrl.dispose();
    noteCtrl.dispose();
    if (ok != true || name.isEmpty || number.isEmpty) return;

    _contactGroup[number] = group;
    _contactSim[number] = sim;
    await _prefs?.setString('pc_contact_group', jsonEncode(_contactGroup));
    await _prefs?.setString('pc_contact_sim', jsonEncode(_contactSim));
    try {
      await kCall.invokeMethod('upsertContact', {
        'name': name,
        'number': number,
        'note': note,
      });
    } catch (_) {}
    await _refreshPhoneData();
    _toast('נשמר איש הקשר: $name');
  }

  Future<void> _mergeDuplicateContacts() async {
    final seen = <String, Map<String, dynamic>>{};
    var removed = 0;
    for (final c in _contacts) {
      final norm = normalizePhone((c['number'] ?? '').toString());
      if (norm.isEmpty) continue;
      if (seen.containsKey(norm)) {
        removed++;
        final id = (c['id'] ?? '').toString();
        if (id.isNotEmpty) {
          try {
            await kCall.invokeMethod('deleteContact', {'id': id});
          } catch (_) {}
        }
      } else {
        seen[norm] = c;
      }
    }
    await _refreshPhoneData();
    _toast(
      removed == 0
          ? 'לא נמצאו כפילויות באנשי הקשר'
          : 'מוזגו $removed כפילויות בהצלחה',
    );
  }

  Widget _buildFullScreenCallOverlay() {
    final tint = avatarColorFor(_liveName);
    final isRinging = _callState == 'ringing';
    final statusText = isRinging
        ? 'שיחה נכנסת...'
        : (_callState == 'dialing'
            ? 'מחייג...'
            : (_onHold ? 'בהמתנה' : fmtCallDuration(_liveDurationSec)));

    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (_livePhoto != null && _livePhoto!.isNotEmpty) ...[
            Image.memory(
              _livePhoto!,
              fit: BoxFit.cover,
              gaplessPlayback: true,
            ),
            BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      const Color(0x9904070D),
                      tint.withValues(alpha: 0.42),
                      const Color(0xE604070D),
                    ],
                  ),
                ),
              ),
            ),
          ] else
            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    tint.withValues(alpha: 0.72),
                    const Color(0xFF06101E),
                    const Color(0xFF04070D),
                  ],
                ),
              ),
            ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 22, 18, 22),
              child: Column(
                children: [
                  Text(
                    statusText,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFFBAE6FD),
                    ),
                  ),
                  const SizedBox(height: 16),
                  ContactAvatar(
                    name: _liveName,
                    photoBytes: _livePhoto,
                    size: 112,
                  ),
                  const SizedBox(height: 14),
                  Text(
                    _liveName,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                  if (_liveNumber.isNotEmpty && _liveNumber != _liveName)
                    Text(
                      _liveNumber,
                      style: const TextStyle(
                        fontSize: 13.5,
                        color: Color(0xFFE2E8F0),
                      ),
                    ),
                  const Spacer(),
                  if (_showInCallPad && !isRinging) ...[
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: ['1', '2', '3', '4', '5', '6', '7', '8', '9', '*', '0', '#']
                            .map((d) => _pill(
                                  icon: Icons.dialpad_rounded,
                                  label: d,
                                  onTap: () => kCall.invokeMethod('callAction', {
                                    'action': 'dtmf',
                                    'digit': d,
                                  }),
                                ))
                            .toList(),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (!isRinging)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        _pill(
                          icon: _muted
                              ? Icons.mic_off_rounded
                              : Icons.mic_rounded,
                          label: _muted ? 'מושתק' : 'השתק',
                          active: _muted,
                          onTap: () {
                            setState(() => _muted = !_muted);
                            kCall.invokeMethod('callAction', {
                              'action': 'mute',
                              'value': _muted,
                            });
                          },
                        ),
                        _pill(
                          icon: Icons.volume_up_rounded,
                          label: 'רמקול',
                          active: _speaker,
                          onTap: () {
                            setState(() => _speaker = !_speaker);
                            kCall.invokeMethod('callAction', {
                              'action': 'speaker',
                              'value': _speaker,
                            });
                          },
                        ),
                        _pill(
                          icon: Icons.pause_rounded,
                          label: _onHold ? 'המשך' : 'החזקה',
                          active: _onHold,
                          onTap: () {
                            setState(() => _onHold = !_onHold);
                            kCall.invokeMethod('callAction', {
                              'action': 'hold',
                              'value': _onHold,
                            });
                          },
                        ),
                        _pill(
                          icon: Icons.dialpad_rounded,
                          label: 'שלוחות',
                          active: _showInCallPad,
                          onTap: () =>
                              setState(() => _showInCallPad = !_showInCallPad),
                        ),
                        if (_hasWaitingCall)
                          _pill(
                            icon: Icons.call_merge_rounded,
                            label: 'מזג שיחות',
                            active: true,
                            onTap: () => kCall.invokeMethod(
                              'callAction',
                              {'action': 'merge'},
                            ),
                          ),
                      ],
                    ),
                  const SizedBox(height: 22),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _GlowFocus(
                        radius: 34,
                        onActivate: () => kCall.invokeMethod(
                          'callAction',
                          {'action': 'hangup'},
                        ),
                        child: Container(
                          width: 66,
                          height: 66,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: Color(0xFFEF4444),
                          ),
                          child: const Icon(
                            Icons.call_end_rounded,
                            size: 32,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      if (isRinging)
                        _GlowFocus(
                          radius: 34,
                          onActivate: () => kCall.invokeMethod(
                            'callAction',
                            {'action': 'answer'},
                          ),
                          child: Container(
                            width: 66,
                            height: 66,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: Color(0xFF10B981),
                            ),
                            child: const Icon(
                              Icons.call_rounded,
                              size: 32,
                              color: Colors.white,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDialerTab() {
    final matches = _dial.isEmpty
        ? <Map<String, dynamic>>[]
        : (_contacts.where((c) {
            final numNorm = normalizePhone((c['number'] ?? '').toString());
            final name = (c['name'] ?? '').toString();
            final nameT9 = toT9Digits(name);
            return numNorm.contains(_dial) ||
                nameT9.contains(_dial) ||
                name.toLowerCase().contains(_dial.toLowerCase());
          }).toList()
            ..sort((a, b) {
              final af = _favNumbers
                  .contains(normalizePhone((a['number'] ?? '').toString()));
              final bf = _favNumbers
                  .contains(normalizePhone((b['number'] ?? '').toString()));
              if (af != bf) return af ? -1 : 1;
              return (a['name'] ?? '')
                  .toString()
                  .compareTo((b['name'] ?? '').toString());
            }))
            .take(3)
            .toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      children: [
        Row(
          children: [
            PhoneKolCallBadge(size: 40, active: _dial.isNotEmpty),
            const SizedBox(width: 10),
            Expanded(
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  _dial.isEmpty ? 'הקלידו מספר או T9' : _dial,
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: _dial.isEmpty ? 15 : 26,
                    fontWeight: FontWeight.w900,
                    color: _dial.isEmpty
                        ? const Color(0xFF94A3B8)
                        : Colors.white,
                  ),
                ),
              ),
            ),
            if (_dial.isNotEmpty)
              _GlowFocus(
                radius: 14,
                onActivate: () => setState(
                  () => _dial = _dial.substring(0, _dial.length - 1),
                ),
                onLongActivate: () => setState(() => _dial = ''),
                child: const Padding(
                  padding: EdgeInsets.all(8),
                  child: Icon(Icons.backspace_outlined,
                      size: 20, color: Color(0xFFCBD5E1)),
                ),
              ),
          ],
        ),
        if (matches.isNotEmpty) ...[
          const SizedBox(height: 6),
          ...matches.map((m) {
            final name = (m['name'] ?? '').toString();
            final number = (m['number'] ?? '').toString();
            return _GlowFocus(
              margin: const EdgeInsets.only(bottom: 5),
              radius: 12,
              onActivate: () => _placeCall(number, label: name),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0x2038BDF8),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    ContactAvatar(
                      name: name,
                      photoBytes: tryDecodeB64(m['photoB64']),
                      size: 30,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '$name • $number',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ),
                    const Icon(Icons.call_rounded,
                        size: 16, color: Color(0xFF38BDF8)),
                  ],
                ),
              ),
            );
          }),
        ],
        const SizedBox(height: 8),
        Directionality(
          textDirection: TextDirection.ltr,
          child: GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _keypad.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 7,
              crossAxisSpacing: 7,
              childAspectRatio: 1.65,
            ),
            itemBuilder: (_, idx) {
              final k = _keypad[idx];
              final digit = k['d']!;
              return _GlowFocus(
                radius: 14,
                onActivate: () => setState(() => _dial += digit),
                onLongActivate: () async {
                  if (digit == '0') {
                    setState(() => _dial += '+');
                  } else if (_speedDial[digit]?.isNotEmpty == true) {
                    await _placeCall(_speedDial[digit]!);
                  }
                },
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xB80D1321),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0x22FFFFFF)),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        digit,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                        ),
                      ),
                      if (k['sub']!.isNotEmpty)
                        Text(
                          k['sub']!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 8.5,
                            color: Color(0xFF94A3B8),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (_dial.isNotEmpty) ...[
              _pill(
                icon: Icons.person_add_alt_1_rounded,
                label: 'שמור',
                onTap: () => _saveContactDialog(initialNumber: _dial),
              ),
              const SizedBox(width: 8),
            ],
            _pill(
              icon: Icons.content_paste_rounded,
              label: 'הדבק',
              onTap: () async {
                final data = await Clipboard.getData('text/plain');
                final clean = normalizePhone(data?.text ?? '');
                if (clean.isNotEmpty) setState(() => _dial = clean);
              },
            ),
            const SizedBox(width: 10),
            _GlowFocus(
              radius: 30,
              onActivate: () => _placeCall(_dial),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 11),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981),
                  borderRadius: BorderRadius.circular(30),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.call_rounded, size: 22, color: Colors.white),
                    SizedBox(width: 6),
                    Text(
                      'חייג',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildLogsTab() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final filtered = _logFilter == 'all'
        ? _callLogs
        : _callLogs
            .where((l) => (l['type'] ?? '').toString() == _logFilter)
            .toList();

    final grouped = <Map<String, dynamic>>[];
    for (final item in filtered) {
      final norm = normalizePhone((item['number'] ?? '').toString());
      if (grouped.isNotEmpty &&
          normalizePhone((grouped.last['number'] ?? '').toString()) == norm) {
        grouped.last['count'] = ((grouped.last['count'] as int?) ?? 1) + 1;
      } else {
        grouped.add({...item, 'count': 1});
      }
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: _pill(
                  icon: Icons.filter_list_rounded,
                  label: 'סינון: ${_logFilterLabels[_logFilter]}',
                  active: _logFilter != 'all',
                  onTap: () => _pickOptionSheet<String>(
                    title: 'סינון יומן שיחות',
                    subtitle: 'בחרו אילו שיחות להציג',
                    options: _logFilterLabels.entries.toList(),
                    currentValue: _logFilter,
                    onSelected: (v) => _logFilter = v,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              _pill(
                icon: Icons.refresh_rounded,
                label: 'רענון',
                onTap: () async {
                  setState(() => _loading = true);
                  await _refreshPhoneData();
                  await _exportStateToLauncher();
                },
              ),
            ],
          ),
        ),
        Expanded(
          child: grouped.isEmpty
              ? const Center(
                  child: Text(
                    'אין רשומות שיחה להצגה',
                    style: TextStyle(color: Color(0xFF94A3B8)),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                  itemCount: grouped.length,
                  itemBuilder: (_, idx) {
                    final item = grouped[idx];
                    final numStr = (item['number'] ?? '').toString();
                    final contact = _findContactByNumber(numStr);
                    final rawName = (item['name'] ?? '').toString();
                    final title = rawName.isNotEmpty
                        ? rawName
                        : ((contact?['name'] ?? '').toString().isNotEmpty
                            ? (contact!['name'] ?? '').toString()
                            : (numStr.isEmpty ? 'מספר חסוי' : numStr));
                    final count = (item['count'] as int?) ?? 1;
                    final type = (item['type'] ?? '').toString();
                    final dur = (item['duration'] as int?) ?? 0;
                    final tint = type == 'missed'
                        ? const Color(0xFFF87171)
                        : const Color(0xFF38BDF8);
                    return _GlowFocus(
                      margin: const EdgeInsets.only(bottom: 7),
                      radius: 14,
                      onActivate: () => _placeCall(numStr, label: title),
                      onLongActivate: () => _saveContactDialog(
                        initialName: rawName,
                        initialNumber: numStr,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xB80D1321),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: type == 'missed'
                                ? const Color(0x44F87171)
                                : const Color(0x1EFFFFFF),
                          ),
                        ),
                        child: Row(
                          children: [
                            ContactAvatar(
                              name: title,
                              photoBytes: tryDecodeB64(contact?['photoB64']),
                              size: 38,
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    count > 1 ? '$title ($count)' : title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: type == 'missed'
                                          ? const Color(0xFFFCA5A5)
                                          : Colors.white,
                                    ),
                                  ),
                                  Text(
                                    '$numStr • ${fmtCallDuration(dur)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 11, color: tint),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(Icons.call_rounded,
                                size: 18, color: Color(0xFF10B981)),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildContactsTab() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final q = _contactQuery.trim().toLowerCase();
    final list = _contacts.where((c) {
      final norm = normalizePhone((c['number'] ?? '').toString());
      if (_selectedGroup == 'מועדפים' && !_favNumbers.contains(norm)) {
        return false;
      } else if (_selectedGroup != 'הכול' &&
          _selectedGroup != 'מועדפים' &&
          (_contactGroup[norm] ?? '') != _selectedGroup) {
        return false;
      }
      if (q.isEmpty) return true;
      return '${c['name']} ${c['number']}'.toLowerCase().contains(q);
    }).toList()
      ..sort((a, b) {
        final af = _favNumbers
            .contains(normalizePhone((a['number'] ?? '').toString()));
        final bf = _favNumbers
            .contains(normalizePhone((b['number'] ?? '').toString()));
        if (af != bf) return af ? -1 : 1;
        return (a['name'] ?? '')
            .toString()
            .compareTo((b['name'] ?? '').toString());
      });

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _contactSearchCtrl,
                  onChanged: (v) => setState(() => _contactQuery = v),
                  decoration: const InputDecoration(
                    hintText: 'חיפוש איש קשר או מספר...',
                    isDense: true,
                    filled: true,
                    fillColor: Color(0xB80D1321),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              _pill(
                icon: Icons.person_add_alt_1_rounded,
                label: 'חדש',
                active: true,
                onTap: () => _saveContactDialog(),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
          child: Align(
            alignment: Alignment.centerRight,
            child: _pill(
              icon: Icons.label_outline_rounded,
              label: 'תווית: $_selectedGroup',
              active: _selectedGroup != 'הכול',
              onTap: () => _pickOptionSheet<String>(
                title: 'סינון לפי תווית',
                subtitle: 'בחרו קבוצת אנשי קשר',
                options: _groupChoices
                    .map((g) => MapEntry<String, String>(g, g))
                    .toList(),
                currentValue: _selectedGroup,
                onSelected: (v) => _selectedGroup = v,
              ),
            ),
          ),
        ),
        Expanded(
          child: list.isEmpty
              ? const Center(
                  child: Text(
                    'לא נמצאו אנשי קשר',
                    style: TextStyle(color: Color(0xFF94A3B8)),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                  itemCount: list.length,
                  itemBuilder: (_, idx) {
                    final c = list[idx];
                    final name = (c['name'] ?? '').toString();
                    final numStr = (c['number'] ?? '').toString();
                    final norm = normalizePhone(numStr);
                    final fav = _favNumbers.contains(norm);
                    return _GlowFocus(
                      margin: const EdgeInsets.only(bottom: 7),
                      radius: 14,
                      onActivate: () => _placeCall(numStr, label: name),
                      onLongActivate: () => _saveContactDialog(
                        initialName: name,
                        initialNumber: numStr,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xB80D1321),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: [
                            ContactAvatar(
                              name: name,
                              photoBytes: tryDecodeB64(c['photoB64']),
                              size: 38,
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700),
                                  ),
                                  Text(
                                    numStr,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Color(0xFF94A3B8),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: Icon(
                                fav
                                    ? Icons.star_rounded
                                    : Icons.star_border_rounded,
                                size: 19,
                                color: fav ? const Color(0xFFF59E0B) : null,
                              ),
                              onPressed: () async {
                                setState(() {
                                  if (_favNumbers.contains(norm)) {
                                    _favNumbers.remove(norm);
                                  } else {
                                    _favNumbers.add(norm);
                                  }
                                });
                                await _prefs?.setStringList(
                                    'pc_favs', _favNumbers.toList());
                              },
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildBlockSubpage() {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: _pill(
            icon: Icons.arrow_forward_rounded,
            label: 'חזרה להגדרות',
            onTap: () => setState(() => _inBlockSubpage = false),
          ),
        ),
        const SizedBox(height: 10),
        _settingsCard('סינון וחסימת שיחות (אופליין)', [
          _settingSelectRow(
            icon: Icons.shield_outlined,
            title: 'פעולה בשיחה חסומה',
            subtitle: 'בחרו איך לטפל במספרים חסומים',
            valueLabel: _blockModeLabels[_blockMode] ?? 'דחייה שקטה',
            onTap: () => _pickOptionSheet<String>(
              title: 'פעולה בשיחה חסומה',
              subtitle: 'מופעל דרך CallScreeningService במכשיר',
              options: _blockModeLabels.entries.toList(),
              currentValue: _blockMode,
              onSelected: (v) async {
                _blockMode = v;
                await _prefs?.setString('pc_block_mode', v);
                await _syncNativeRules();
              },
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('חסימת מספרים חסויים',
                style: TextStyle(fontSize: 13)),
            value: _blockHidden,
            onChanged: (v) async {
              setState(() => _blockHidden = v);
              await _prefs?.setBool('pc_block_hidden', v);
              await _syncNativeRules();
            },
          ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _blockRuleCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    hintText: 'מספר או קידומת (למשל 077)...',
                    isDense: true,
                    filled: true,
                    fillColor: Color(0xFF060A14),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              _pill(
                icon: Icons.block_rounded,
                label: 'חסום',
                active: true,
                onTap: () async {
                  final rule = normalizePhone(_blockRuleCtrl.text);
                  if (rule.isEmpty || _blockedRules.contains(rule)) return;
                  _blockRuleCtrl.clear();
                  setState(() => _blockedRules.add(rule));
                  await _prefs?.setStringList('pc_blocked', _blockedRules);
                  await _syncNativeRules();
                },
              ),
            ],
          ),
          if (_blockedRules.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _blockedRules
                  .map((r) => _pill(
                        icon: Icons.close_rounded,
                        label: r,
                        active: true,
                        onTap: () async {
                          setState(() => _blockedRules.remove(r));
                          await _prefs?.setStringList(
                              'pc_blocked', _blockedRules);
                          await _syncNativeRules();
                        },
                      ))
                  .toList(),
            ),
          ],
        ]),
      ],
    );
  }

  Widget _buildAboutSubpage() {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: _pill(
            icon: Icons.arrow_forward_rounded,
            label: 'חזרה להגדרות',
            onTap: () => setState(() => _inAboutSubpage = false),
          ),
        ),
        const SizedBox(height: 12),
        _settingsCard('אודות • פוֹן קוֹל', [
          const Text(
            'Phone Call • גרסה 2.0 • מבית פוֹן קוֹל',
            style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 8),
          const Text(
            'האפליקציה פותחה על ידי פוֹן קוֹל — כל מה שצריך לפלאפון הכשר במקום אחד. תמיכה: phonekol6512@gmail.com',
            style: TextStyle(
                fontSize: 12.8, color: Color(0xFFCBD5E1), height: 1.5),
          ),
          const SizedBox(height: 10),
          const Text(
            'מבית פוֹן קוֹל מחכות לכם עוד מגוון רחב של אפליקציות וכלים חכמים למכשיר הכשר וחצי הטאץ׳ — כולם מתעדכנים ומתרחבים כל הזמן באתר שלנו.',
            style: TextStyle(
                fontSize: 12.3, color: Color(0xFFE2E8F0), height: 1.55),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _pill(
                icon: Icons.public_rounded,
                label: 'אתר פוֹן קוֹל',
                active: true,
                onTap: () =>
                    kCall.invokeMethod('openUrl', {'url': kPhoneKolSite}),
              ),
              _pill(
                icon: Icons.call_rounded,
                label: '077-301-6512',
                active: true,
                onTap: () =>
                    kCall.invokeMethod('openUrl', {'url': 'tel:0773016512'}),
              ),
            ],
          ),
        ]),
      ],
    );
  }

  Widget _buildSettingsTab() {
    if (_inAboutSubpage) return _buildAboutSubpage();
    if (_inBlockSubpage) return _buildBlockSubpage();
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const Text(
          'הגדרות',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 10),
        _settingsCard('חייגן ברירת מחדל וחסימה', [
          _settingSelectRow(
            icon: Icons.phone_in_talk_rounded,
            title: 'הגדרת Phone Call כחייגן ראשי',
            subtitle: 'מפעיל מסך שיחה מלא עם תמונת רקע',
            valueLabel: _isDefaultDialer ? 'פעיל' : 'לחצו להגדרה',
            onTap: () async {
              await kCall.invokeMethod('requestDefaultDialer');
              await _syncNativeRules();
              if (mounted) setState(() {});
            },
          ),
          _settingSelectRow(
            icon: Icons.block_rounded,
            title: 'רשימת חסימה ומספרים חסויים',
            subtitle: 'מספרים מלאים או קידומות שיווק',
            valueLabel: '${_blockedRules.length} כללים',
            onTap: () => setState(() => _inBlockSubpage = true),
          ),
        ]),
        _settingsCard('חיוג, סים ואנשי קשר', [
          _settingSelectRow(
            icon: Icons.sim_card_rounded,
            title: 'כרטיס סים לחיוג',
            subtitle: 'בחירת קו ברירת מחדל לשיחות יוצאות',
            valueLabel: _simLabels[_simPref] ?? 'שאל בכל שיחה',
            onTap: () => _pickOptionSheet<String>(
              title: 'כרטיס סים לחיוג',
              subtitle: 'בחרו קו מתוך הרשימה',
              options: _simLabels.entries.toList(),
              currentValue: _simPref,
              onSelected: (v) async {
                _simPref = v;
                await _prefs?.setString('pc_sim', v);
                await _exportStateToLauncher();
              },
            ),
          ),
          _settingSelectRow(
            icon: Icons.dialpad_rounded,
            title: 'חיוג מהיר (מקשים 2–9)',
            subtitle: 'בחירת איש קשר ישירות מהרשימה',
            valueLabel: '${_speedDial.length} מוגדרים',
            onTap: () => _pickOptionSheet<String>(
              title: 'בחירת מקש חיוג מהיר',
              subtitle: 'בחרו מקש לשיוך איש קשר',
              options: ['2', '3', '4', '5', '6', '7', '8', '9']
                  .map((d) => MapEntry<String, String>(
                        d,
                        _speedDial[d]?.isNotEmpty == true
                            ? 'מקש $d • ${_speedDial[d]}'
                            : 'מקש $d • פנוי',
                      ))
                  .toList(),
              currentValue: '2',
              onSelected: (digit) async {
                if (_contacts.isEmpty) {
                  _toast('אין אנשי קשר זמינים');
                  return;
                }
                await _pickOptionSheet<String>(
                  title: 'בחירת איש קשר למקש $digit',
                  subtitle: 'לחיצה ארוכה על $digit תחייג אליו',
                  options: _contacts
                      .take(40)
                      .map((c) => MapEntry<String, String>(
                            normalizePhone((c['number'] ?? '').toString()),
                            '${c['name']} • ${c['number']}',
                          ))
                      .toList(),
                  currentValue: _speedDial[digit] ?? '',
                  onSelected: (numStr) async {
                    _speedDial[digit] = numStr;
                    await _prefs?.setString(
                        'pc_speed_dial', jsonEncode(_speedDial));
                    _toast('מקש $digit שויך אל $numStr');
                  },
                );
              },
            ),
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _pill(
                icon: Icons.merge_type_rounded,
                label: 'מיזוג כפילויות',
                onTap: _mergeDuplicateContacts,
              ),
              _pill(
                icon: Icons.upload_file_rounded,
                label: 'ייצוא גיבוי VCF',
                onTap: () async {
                  final path =
                      await kCall.invokeMethod<String>('exportVcf') ?? '';
                  _toast(path.isNotEmpty ? 'נשמר: $path' : 'הייצוא נכשל');
                },
              ),
              _pill(
                icon: Icons.download_rounded,
                label: 'ייבוא גיבוי VCF',
                onTap: () async {
                  final n = await kCall.invokeMethod<int>('importVcf') ?? 0;
                  await _refreshPhoneData();
                  _toast('יובאו $n אנשי קשר');
                },
              ),
            ],
          ),
        ]),
        _settingsCard('שמע, נגנים ומסך הבית', [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('הקראת שם מתקשר / חיוג בעברית',
                style: TextStyle(fontSize: 13)),
            value: _speakCaller,
            onChanged: (v) async {
              setState(() => _speakCaller = v);
              await _prefs?.setBool('pc_speak', v);
              await _syncNativeRules();
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('השהיה והמשך אוטומטי של Phone Play',
                style: TextStyle(fontSize: 13)),
            value: _pauseMusicOnCall,
            onChanged: (v) async {
              setState(() => _pauseMusicOnCall = v);
              await _prefs?.setBool('pc_pause_music', v);
              await _syncNativeRules();
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('חיבור וסנכרון חי מול Phone Home',
                style: TextStyle(fontSize: 13)),
            value: _externalLink,
            onChanged: (v) async {
              setState(() => _externalLink = v);
              await _prefs?.setBool('pc_ext_link', v);
              await _syncNativeRules();
              await _exportStateToLauncher();
            },
          ),
          Align(
            alignment: Alignment.centerRight,
            child: _pill(
              icon: Icons.info_outline_rounded,
              label: 'אודות • פוֹן קוֹל',
              onTap: () => setState(() => _inAboutSubpage = true),
            ),
          ),
        ]),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_callState != 'idle') {
      return _buildFullScreenCallOverlay();
    }
    final pages = <Widget>[
      _buildDialerTab(),
      _buildLogsTab(),
      _buildContactsTab(),
      _buildSettingsTab(),
    ];
    final safeTab = _tab.clamp(0, pages.length - 1);

    const navItems = <Map<String, dynamic>>[
      {'icon': Icons.dialpad_rounded, 'label': 'חייגן', 'idx': 0},
      {'icon': Icons.history_rounded, 'label': 'יומן', 'idx': 1},
      {'icon': Icons.contacts_rounded, 'label': 'קשר', 'idx': 2},
      {'icon': Icons.settings_rounded, 'label': 'הגדרות', 'idx': 3},
    ];

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: [0.0, 0.52, 1.0],
            colors: [
              Color(0xFF0E3A5D),
              Color(0xFF071525),
              Color(0xFF04070D),
            ],
          ),
        ),
        child: SafeArea(child: pages[safeTab]),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.fromLTRB(6, 4, 6, 6),
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
          decoration: BoxDecoration(
            color: const Color(0xE00B111E),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0x28FFFFFF)),
          ),
          child: Row(
            children: navItems.map((item) {
              final idx = item['idx'] as int;
              final active = safeTab == idx;
              final color =
                  active ? const Color(0xFF38BDF8) : const Color(0xFFCBD5E1);
              return Expanded(
                child: _GlowFocus(
                  radius: 12,
                  onActivate: () => setState(() {
                    _inAboutSubpage = false;
                    _inBlockSubpage = false;
                    _tab = idx;
                  }),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    decoration: BoxDecoration(
                      color: active
                          ? const Color(0x2838BDF8)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(item['icon'] as IconData, size: 18, color: color),
                        const SizedBox(height: 2),
                        Text(
                          item['label'] as String,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: color,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ),
    );
  }
}
