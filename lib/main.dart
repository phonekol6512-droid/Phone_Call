import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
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

String fmtCallTimestamp(int ms) {
  if (ms <= 0) return '';
  final dt = DateTime.fromMillisecondsSinceEpoch(ms);
  final now = DateTime.now();
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  final sameDay =
      dt.year == now.year && dt.month == now.month && dt.day == now.day;
  if (sameDay) return 'היום, $hh:$mm';
  return '${dt.day}/${dt.month} • $hh:$mm';
}

const Map<String, String> kSmartDigitMap = {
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

String nameToDigits(String text) {
  final buf = StringBuffer();
  for (final rune in text.toLowerCase().runes) {
    final ch = String.fromCharCode(rune);
    if (kSmartDigitMap.containsKey(ch)) {
      buf.write(kSmartDigitMap[ch]);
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
    return CustomPaint(
      size: Size(size, size),
      painter: _PhoneKolCallLogoPainter(active: active),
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
    final grad = const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF38BDF8), Color(0xFF818CF8)],
    ).createShader(Rect.fromCircle(center: c, radius: 22 * s));
    final muted = const LinearGradient(
      colors: [Color(0xFF64748B), Color(0xFF475569)],
    ).createShader(Rect.fromCircle(center: c, radius: 22 * s));

    canvas.drawCircle(
      c,
      21 * s,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0 * s
        ..shader = grad,
    );

    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(-math.pi / 4);
    final handsetPaint = Paint()..shader = active ? grad : muted;
    final handset = Path()
      ..moveTo(-10.5 * s, -4.5 * s)
      ..quadraticBezierTo(-10.5 * s, -8.2 * s, -6.5 * s, -8.2 * s)
      ..lineTo(-4.0 * s, -8.2 * s)
      ..quadraticBezierTo(-2.5 * s, -8.2 * s, -2.5 * s, -5.0 * s)
      ..lineTo(-2.5 * s, -2.5 * s)
      ..quadraticBezierTo(0, -1.6 * s, 2.5 * s, -2.5 * s)
      ..lineTo(2.5 * s, -5.0 * s)
      ..quadraticBezierTo(2.5 * s, -8.2 * s, 4.0 * s, -8.2 * s)
      ..lineTo(6.5 * s, -8.2 * s)
      ..quadraticBezierTo(10.5 * s, -8.2 * s, 10.5 * s, -4.5 * s)
      ..quadraticBezierTo(10.5 * s, 4.8 * s, 0, 5.2 * s)
      ..quadraticBezierTo(-10.5 * s, 4.8 * s, -10.5 * s, -4.5 * s)
      ..close();
    canvas.drawPath(handset, handsetPaint);
    canvas.restore();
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

  static const _deviceTierLabels = <String, String>{
    'kosher': 'כשר מלא (שיחות בלבד)',
    'half_touch': 'חצי טאץ׳ (שיחות + SMS)',
    'extended': 'מורחב (כל האפשרויות)',
  };

  static const _ttsModeLabels = <String, String>{
    'incoming': 'שיחה נכנסת בלבד (ברירת מחדל)',
    'incoming_and_dial': 'שיחה נכנסת וחיוג יוצא',
    'headset_only': 'כשמחוברת אוזניית בלוטוס בלבד',
    'off': 'כבוי',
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
    {'d': '2', 'sub': 'א ב ג'},
    {'d': '3', 'sub': 'ד ה ו'},
    {'d': '4', 'sub': 'ז ח ט'},
    {'d': '5', 'sub': 'י כ ל'},
    {'d': '6', 'sub': 'מ נ ס'},
    {'d': '7', 'sub': 'ע פ צ'},
    {'d': '8', 'sub': 'ק ר ש'},
    {'d': '9', 'sub': 'ת'},
    {'d': '*', 'sub': ''},
    {'d': '0', 'sub': '+'},
    {'d': '#', 'sub': ''},
  ];

  SharedPreferences? _prefs;
  int _tab = 0; // נפתח אוטומטית על יומן השיחות
  bool _inAboutSubpage = false;
  bool _inBlockSubpage = false;
  bool _loading = false;
  bool _isDefaultDialer = false;

  String _dial = '';
  String _contactQuery = '';
  String _selectedGroup = 'הכול';
  String _logFilter = 'all';
  String _simPref = 'ask';
  String _deviceTier = 'half_touch';
  String _ttsMode = 'incoming';
  String _blockMode = 'reject';
  bool _blockHidden = false;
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
  bool _callMinimized = false;
  String _liveNumber = '';
  String _liveName = '';
  Uint8List? _livePhoto;
  int _liveDurationSec = 0;
  bool _muted = false;
  String _audioRoute = 'earpiece'; // earpiece | speaker | bluetooth
  List<String> _btDevices = [];
  String _activeBtName = '';
  bool _onHold = false;
  bool _hasWaitingCall = false;
  bool _isConference = false;
  bool _recording = false;
  int _recordSec = 0;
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
    _deviceTier = p.getString('pc_tier') ?? 'half_touch';
    _ttsMode = p.getString('pc_tts_mode') ?? 'incoming';
    _blockMode = p.getString('pc_block_mode') ?? 'reject';
    _blockHidden = p.getBool('pc_block_hidden') ?? false;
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
        'ttsMode': _ttsMode,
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
    final isConf = map['isConference'] == true;
    final resolvedName = isConf
        ? 'שיחת ועידה'
        : (incomingName.isNotEmpty
            ? incomingName
            : ((contact?['name'] ?? '').toString().isNotEmpty
                ? (contact!['name'] ?? '').toString()
                : (numStr.isEmpty ? 'מספר חסוי' : numStr)));
    final photo =
        tryDecodeB64(map['photoB64']) ?? tryDecodeB64(contact?['photoB64']);
    final btList = ((map['btDevices'] as List?) ?? [])
        .map((e) => e.toString())
        .where((e) => e.isNotEmpty)
        .toList();

    _callTicker?.cancel();
    if (nextState == 'active') {
      _callTicker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted && _callState == 'active') {
          setState(() {
            _liveDurationSec++;
            if (_recording) _recordSec++;
          });
        }
      });
    } else if (nextState == 'idle') {
      _liveDurationSec = 0;
      _recordSec = 0;
      _recording = false;
      _muted = false;
      _onHold = false;
      _callMinimized = false;
      _isConference = false;
      unawaited(_refreshPhoneData());
    }

    if (mounted) {
      setState(() {
        if (_callState == 'idle' && nextState != 'idle') {
          _callMinimized = false;
        }
        _callState = nextState;
        _liveNumber = numStr;
        _liveName = resolvedName;
        _livePhoto = photo;
        _muted = map['muted'] == true;
        _audioRoute = (map['audioRoute'] ?? _audioRoute).toString();
        _btDevices = btList;
        _activeBtName = (map['activeBtName'] ??
                (btList.isNotEmpty ? btList.first : ''))
            .toString();
        _onHold = nextState == 'holding';
        _hasWaitingCall = map['hasWaiting'] == true;
        _isConference = isConf;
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
      if (normalizePhone((c['number'] ?? '').toString()) == norm ||
          normalizePhone((c['secondaryNumber'] ?? '').toString()) == norm) {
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
        setState(() {
          _dial = _lastDialed;
          _tab = 1;
        });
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
        'speak': (!emergency && _ttsMode == 'incoming_and_dial')
            ? 'מחייג אל $display'
            : '',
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
  String get _audioRouteLabel {
    if (_audioRoute == 'speaker') return 'רמקול';
    if (_audioRoute == 'bluetooth') {
      return _activeBtName.isNotEmpty ? _activeBtName : 'בלוטוס';
    }
    return 'אפרכסת';
  }

  IconData get _audioRouteIcon {
    if (_audioRoute == 'speaker') return Icons.volume_up_rounded;
    if (_audioRoute == 'bluetooth') return Icons.bluetooth_audio_rounded;
    return Icons.phone_in_talk_rounded;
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

  Future<void> _openAudioRouteSheet() async {
    final options = <MapEntry<String, String>>[
      const MapEntry('earpiece', 'מצב שיחה רגיל (אפרכסת)'),
      const MapEntry('speaker', 'רמקול'),
      if (_btDevices.isEmpty)
        const MapEntry('bluetooth', 'אוזניות בלוטוס')
      else
        ..._btDevices.map(
          (name) => MapEntry('bt:$name', 'בלוטוס • $name'),
        ),
    ];
    final current = _audioRoute == 'bluetooth' && _activeBtName.isNotEmpty
        ? 'bt:$_activeBtName'
        : _audioRoute;
    await _pickOptionSheet<String>(
      title: 'יציאת שמע בשיחה',
      subtitle: 'בחירה בין אפרכסת, רמקול ואוזניות בלוטוס מחוברות',
      options: options,
      currentValue: current,
      onSelected: (choice) async {
        if (choice.startsWith('bt:')) {
          final dev = choice.substring(3);
          _audioRoute = 'bluetooth';
          _activeBtName = dev;
          await kCall.invokeMethod('callAction', {
            'action': 'audioRoute',
            'route': 'bluetooth',
            'device': dev,
          });
        } else {
          _audioRoute = choice;
          await kCall.invokeMethod('callAction', {
            'action': 'audioRoute',
            'route': choice,
          });
        }
      },
    );
  }

  Future<void> _openInCallKeypadSheet() async {
    final pressed = ValueNotifier<String>('');
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF0B1222),
      isScrollControlled: true,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: ValueListenableBuilder<String>(
                        valueListenable: pressed,
                        builder: (_, val, __) => Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text(
                            val.isEmpty ? 'הקשה בזמן שיחה' : val,
                            textAlign: TextAlign.right,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: val.isEmpty ? 15 : 22,
                              fontWeight: FontWeight.w900,
                              color: val.isEmpty
                                  ? const Color(0xFF94A3B8)
                                  : Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                    _pill(
                      icon: Icons.close_rounded,
                      label: 'סגור',
                      onTap: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: _keypad.length,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      childAspectRatio: 1.85,
                    ),
                    itemBuilder: (_, idx) {
                      final item = _keypad[idx];
                      final d = item['d']!;
                      return _GlowFocus(
                        radius: 14,
                        onActivate: () {
                          pressed.value = '${pressed.value}$d';
                          kCall.invokeMethod('callAction', {
                            'action': 'dtmf',
                            'digit': d,
                          });
                        },
                        child: Container(
                          decoration: BoxDecoration(
                            color: const Color(0xB8111827),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: const Color(0x28FFFFFF)),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                d,
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.white,
                                ),
                              ),
                              if (item['sub']!.isNotEmpty)
                                Text(
                                  item['sub']!,
                                  style: const TextStyle(
                                    fontSize: 9,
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
              ],
            ),
          ),
        ),
      ),
    );
    pressed.dispose();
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

  Future<void> _openContactEditorPage({
    String contactId = '',
    String initialName = '',
    String initialNumber = '',
    String initialSecondary = '',
    String initialNote = '',
    String initialPhotoB64 = '',
  }) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => _ContactEditorScreen(
          contactId: contactId,
          initialName: initialName,
          initialNumber: initialNumber,
          initialSecondary: initialSecondary,
          initialNote: initialNote,
          initialPhotoB64: initialPhotoB64,
          initialGroup: _contactGroup[normalizePhone(initialNumber)] ?? 'משפחה',
          initialSim: _contactSim[normalizePhone(initialNumber)] ?? 'ask',
          simLabels: _simLabels,
          onSavedMeta: (number, group, sim) async {
            _contactGroup[number] = group;
            _contactSim[number] = sim;
            await _prefs?.setString(
                'pc_contact_group', jsonEncode(_contactGroup));
            await _prefs?.setString('pc_contact_sim', jsonEncode(_contactSim));
          },
        ),
      ),
    );
    if (saved == true) {
      await _refreshPhoneData();
      _toast('איש הקשר נשמר');
    }
  }

  Future<void> _openLogDetailsSheet(Map<String, dynamic> groupItem) async {
    final numStr = (groupItem['number'] ?? '').toString();
    final norm = normalizePhone(numStr);
    final contact = _findContactByNumber(numStr);
    final rawName = (groupItem['name'] ?? '').toString();
    final title = rawName.isNotEmpty
        ? rawName
        : ((contact?['name'] ?? '').toString().isNotEmpty
            ? (contact!['name'] ?? '').toString()
            : (numStr.isEmpty ? 'מספר חסוי' : numStr));
    final history = _callLogs
        .where((l) => normalizePhone((l['number'] ?? '').toString()) == norm)
        .take(12)
        .toList();
    final allowSms = _deviceTier != 'kosher' && numStr.isNotEmpty;

    await showModalBottomSheet<void>(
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
                Row(
                  children: [
                    ContactAvatar(
                      name: title,
                      photoBytes: tryDecodeB64(contact?['photoB64']),
                      size: 48,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          if (numStr.isNotEmpty)
                            Text(
                              numStr,
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF94A3B8),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (numStr.isNotEmpty)
                      _pill(
                        icon: Icons.call_rounded,
                        label: 'חייג',
                        active: true,
                        onTap: () {
                          Navigator.pop(ctx);
                          _placeCall(numStr, label: title);
                        },
                      ),
                    if (allowSms)
                      _pill(
                        icon: Icons.sms_outlined,
                        label: 'הודעת SMS',
                        onTap: () {
                          Navigator.pop(ctx);
                          kCall.invokeMethod(
                            'openUrl',
                            {'url': 'sms:$numStr'},
                          );
                        },
                      ),
                    if (numStr.isNotEmpty)
                      _pill(
                        icon: contact == null
                            ? Icons.person_add_alt_1_rounded
                            : Icons.edit_rounded,
                        label:
                            contact == null ? 'שמור איש קשר' : 'ערוך איש קשר',
                        onTap: () {
                          Navigator.pop(ctx);
                          _openContactEditorPage(
                            contactId: (contact?['id'] ?? '').toString(),
                            initialName: (contact?['name'] ?? rawName).toString(),
                            initialNumber: numStr,
                            initialSecondary:
                                (contact?['secondaryNumber'] ?? '').toString(),
                            initialNote: (contact?['note'] ?? '').toString(),
                            initialPhotoB64:
                                (contact?['photoB64'] ?? '').toString(),
                          );
                        },
                      ),
                    if (norm.isNotEmpty)
                      _pill(
                        icon: Icons.content_copy_rounded,
                        label: 'העתק מספר',
                        onTap: () async {
                          await Clipboard.setData(ClipboardData(text: numStr));
                          if (ctx.mounted) Navigator.pop(ctx);
                          _toast('המספר הועתק');
                        },
                      ),
                    if (norm.isNotEmpty)
                      _pill(
                        icon: Icons.block_rounded,
                        label: 'חסום מספר',
                        onTap: () async {
                          if (!_blockedRules.contains(norm)) {
                            _blockedRules.add(norm);
                            await _prefs?.setStringList(
                                'pc_blocked', _blockedRules);
                            await _syncNativeRules();
                          }
                          if (ctx.mounted) Navigator.pop(ctx);
                          _toast('המספר נוסף לרשימת החסימה');
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text(
                  'פירוט שיחות קודמות',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF38BDF8),
                  ),
                ),
                const SizedBox(height: 6),
                ...history.map((h) {
                  final t = (h['type'] ?? '').toString();
                  final kind = t == 'missed'
                      ? 'לא נענתה'
                      : (t == 'incoming' ? 'נכנסת' : 'יוצאת');
                  final dur = (h['duration'] as int?) ?? 0;
                  final dateMs = (h['date'] as int?) ?? 0;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 5),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: const Color(0xB8111827),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '$kind • ${fmtCallTimestamp(dateMs)}',
                            style: TextStyle(
                              fontSize: 11.8,
                              color: t == 'missed'
                                  ? const Color(0xFFFCA5A5)
                                  : const Color(0xFFE2E8F0),
                            ),
                          ),
                        ),
                        Text(
                          fmtCallDuration(dur),
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF94A3B8),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ],
            ),
          ),
        ),
      ),
    );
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

  Widget _buildOngoingCallBanner() {
    return _GlowFocus(
      margin: const EdgeInsets.fromLTRB(10, 6, 10, 2),
      radius: 14,
      onActivate: () => setState(() => _callMinimized = false),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          gradient: const LinearGradient(
            colors: [Color(0xFF065F46), Color(0xFF0C4A6E)],
          ),
          border: Border.all(color: const Color(0x7734D399)),
        ),
        child: Row(
          children: [
            const Icon(Icons.phone_in_talk_rounded,
                size: 18, color: Colors.white),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '$_liveName • ${_callState == 'ringing' ? 'שיחה נכנסת' : fmtCallDuration(_liveDurationSec)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12.2,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
            _pill(
              icon: Icons.open_in_full_rounded,
              label: 'חזור',
              active: true,
              onTap: () => setState(() => _callMinimized = false),
            ),
            const SizedBox(width: 5),
            _pill(
              icon: Icons.call_end_rounded,
              label: 'נתק',
              onTap: () =>
                  kCall.invokeMethod('callAction', {'action': 'hangup'}),
            ),
          ],
        ),
      ),
    );
  }
  Widget _callTile({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool active = false,
    bool danger = false,
  }) {
    final bg = danger
        ? const Color(0x38EF4444)
        : (active ? const Color(0x3638BDF8) : const Color(0x99111827));
    final fg = danger
        ? const Color(0xFFFCA5A5)
        : (active ? const Color(0xFF38BDF8) : const Color(0xFFF1F5F9));
    return _GlowFocus(
      radius: 16,
      onActivate: onTap,
      child: Container(
        width: 88,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: danger
                ? const Color(0x88EF4444)
                : (active ? const Color(0x8838BDF8) : const Color(0x28FFFFFF)),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 21, color: fg),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 10.6,
                fontWeight: FontWeight.w800,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFullScreenCallOverlay() {
    final tint = avatarColorFor(_liveName);
    final isRinging = _callState == 'ringing';
    final statusText = isRinging
        ? 'שיחה נכנסת...'
        : (_callState == 'dialing'
            ? 'מחייג...'
            : (_onHold
                ? 'שיחה בהמתנה'
                : (_recording
                    ? '${fmtCallDuration(_liveDurationSec)} • מקליט ${fmtCallDuration(_recordSec)}'
                    : fmtCallDuration(_liveDurationSec))));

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
                      const Color(0xEB04070D),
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
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 20),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _pill(
                        icon: Icons.keyboard_arrow_down_rounded,
                        label: 'לתפריט הראשי',
                        onTap: () => setState(() => _callMinimized = true),
                      ),
                      _pill(
                        icon: _audioRouteIcon,
                        label: _audioRouteLabel,
                        active: _audioRoute != 'earpiece',
                        onTap: _openAudioRouteSheet,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    statusText,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFFBAE6FD),
                    ),
                  ),
                  const SizedBox(height: 14),
                  ContactAvatar(
                    name: _liveName,
                    photoBytes: _livePhoto,
                    size: 108,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _liveName,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 23,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                  if (_liveNumber.isNotEmpty && _liveNumber != _liveName)
                    Text(
                      _liveNumber,
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFFE2E8F0),
                      ),
                    ),
                  const Spacer(),
                  if (!isRinging)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        _callTile(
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
                        _callTile(
                          icon: _audioRouteIcon,
                          label: _audioRouteLabel,
                          active: _audioRoute != 'earpiece',
                          onTap: _openAudioRouteSheet,
                        ),
                        _callTile(
                          icon: Icons.dialpad_rounded,
                          label: 'מקשים',
                          onTap: _openInCallKeypadSheet,
                        ),
                        _callTile(
                          icon: Icons.pause_rounded,
                          label: _onHold ? 'המשך שיחה' : 'החזקה',
                          active: _onHold,
                          onTap: () {
                            setState(() => _onHold = !_onHold);
                            kCall.invokeMethod('callAction', {
                              'action': 'hold',
                              'value': _onHold,
                            });
                          },
                        ),
                        _callTile(
                          icon: Icons.add_call,
                          label: 'הוסף שיחה',
                          onTap: () => setState(() {
                            _callMinimized = true;
                            _tab = 1;
                          }),
                        ),
                        _callTile(
                          icon: _recording
                              ? Icons.stop_circle_outlined
                              : Icons.fiber_manual_record_rounded,
                          label: _recording ? 'עצור הקלטה' : 'הקלט שיחה',
                          active: _recording,
                          danger: _recording,
                          onTap: () async {
                            final next = !_recording;
                            final ok = await kCall.invokeMethod<bool>(
                                  'callAction',
                                  {
                                    'action': 'record',
                                    'value': next,
                                    'label': _liveName,
                                  },
                                ) ??
                                false;
                            if (mounted) {
                              setState(() {
                                _recording = next && ok;
                                if (!_recording) _recordSec = 0;
                              });
                            }
                            if (next && !ok) {
                              _toast('הקלטת שיחה לא זמינה במכשיר זה');
                            }
                          },
                        ),
                        if (_hasWaitingCall) ...[
                          _callTile(
                            icon: Icons.swap_calls_rounded,
                            label: 'החלף שיחה',
                            active: true,
                            onTap: () => kCall.invokeMethod(
                              'callAction',
                              {'action': 'swap'},
                            ),
                          ),
                          _callTile(
                            icon: Icons.call_merge_rounded,
                            label: 'מזג שיחות',
                            active: true,
                            onTap: () => kCall.invokeMethod(
                              'callAction',
                              {'action': 'merge'},
                            ),
                          ),
                        ],
                      ],
                    ),
                  const SizedBox(height: 20),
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
              PhoneKolCallBadge(size: 34, active: true),
              const SizedBox(width: 8),
              Expanded(
                child: _pill(
                  icon: Icons.filter_list_rounded,
                  label: 'יומן: ${_logFilterLabels[_logFilter]}',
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
                    final dateMs = (item['date'] as int?) ?? 0;
                    final tint = type == 'missed'
                        ? const Color(0xFFF87171)
                        : const Color(0xFF38BDF8);
                    return _GlowFocus(
                      margin: const EdgeInsets.only(bottom: 7),
                      radius: 14,
                      onActivate: () => _openLogDetailsSheet(item),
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
                                    fmtCallTimestamp(dateMs),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 11, color: tint),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(Icons.chevron_left_rounded,
                                size: 19, color: Color(0xFF94A3B8)),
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

  Widget _buildDialerTab() {
    final matches = _dial.isEmpty
        ? <Map<String, dynamic>>[]
        : (_contacts.where((c) {
            final numNorm = normalizePhone((c['number'] ?? '').toString());
            final name = (c['name'] ?? '').toString();
            return numNorm.contains(_dial) ||
                nameToDigits(name).contains(_dial) ||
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
            PhoneKolCallBadge(size: 38, active: _dial.isNotEmpty),
            const SizedBox(width: 10),
            Expanded(
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  _dial.isEmpty ? 'הקישו מספר או שם' : _dial,
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: _dial.isEmpty ? 15 : 27,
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
              childAspectRatio: 1.72,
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
                            fontSize: 9,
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
                onTap: () => _openContactEditorPage(initialNumber: _dial),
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
                onTap: () => _openContactEditorPage(),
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
                      onActivate: () => _openContactEditorPage(
                        contactId: (c['id'] ?? '').toString(),
                        initialName: name,
                        initialNumber: numStr,
                        initialSecondary:
                            (c['secondaryNumber'] ?? '').toString(),
                        initialNote: (c['note'] ?? '').toString(),
                        initialPhotoB64: (c['photoB64'] ?? '').toString(),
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
                              icon: const Icon(Icons.call_rounded,
                                  size: 19, color: Color(0xFF10B981)),
                              onPressed: () => _placeCall(numStr, label: name),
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
        _settingsCard('סינון וחסימת שיחות במכשיר', [
          _settingSelectRow(
            icon: Icons.shield_outlined,
            title: 'פעולה בשיחה חסומה',
            subtitle: 'בחרו איך לטפל במספרים חסומים',
            valueLabel: _blockModeLabels[_blockMode] ?? 'דחייה שקטה',
            onTap: () => _pickOptionSheet<String>(
              title: 'פעולה בשיחה חסומה',
              subtitle: 'פועל מקומית ללא צורך ברשת',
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
            'Phone Call • גרסה 3.0 • מבית פוֹן קוֹל',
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
        _settingsCard('רמת מכשיר וחייגן ראשי', [
          _settingSelectRow(
            icon: Icons.verified_user_outlined,
            title: 'רמת אפשרויות במכשיר',
            subtitle: 'קובע אילו פעולות מופיעות ביומן ובכרטיסים',
            valueLabel: _deviceTierLabels[_deviceTier] ?? 'חצי טאץ׳',
            onTap: () => _pickOptionSheet<String>(
              title: 'רמת אפשרויות במכשיר',
              subtitle: 'מותאם למכשיר כשר מלא או חצי טאץ׳',
              options: _deviceTierLabels.entries.toList(),
              currentValue: _deviceTier,
              onSelected: (v) async {
                _deviceTier = v;
                await _prefs?.setString('pc_tier', v);
              },
            ),
          ),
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
        _settingsCard('הקראת קול, נגן ומסך הבית', [
          _settingSelectRow(
            icon: Icons.record_voice_over_rounded,
            title: 'הקראת שם מתקשר בעברית',
            subtitle: 'ברירת מחדל: שיחה נכנסת בלבד',
            valueLabel: _ttsModeLabels[_ttsMode] ?? 'שיחה נכנסת בלבד',
            onTap: () => _pickOptionSheet<String>(
              title: 'הקראת קול בעברית',
              subtitle: 'בחרו מתי להקריא את שם המתקשר או המספר',
              options: _ttsModeLabels.entries.toList(),
              currentValue: _ttsMode,
              onSelected: (v) async {
                _ttsMode = v;
                await _prefs?.setString('pc_tts_mode', v);
                await _syncNativeRules();
              },
            ),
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

  KeyEventResult _handleHardwareDigitKey(FocusNode node, KeyEvent ev) {
    if (ev is! KeyDownEvent) return KeyEventResult.ignored;
    final label = ev.character ?? '';
    if (label.length == 1 && RegExp(r'^[0-9*#]$').hasMatch(label)) {
      if (_tab != 1) {
        setState(() {
          _tab = 1;
          _dial += label;
        });
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    if (_callState != 'idle' && !_callMinimized) {
      return _buildFullScreenCallOverlay();
    }
    final pages = <Widget>[
      _buildLogsTab(),
      _buildDialerTab(),
      _buildContactsTab(),
      _buildSettingsTab(),
    ];
    final safeTab = _tab.clamp(0, pages.length - 1);

    const navItems = <Map<String, dynamic>>[
      {'icon': Icons.history_rounded, 'label': 'יומן', 'idx': 0},
      {'icon': Icons.dialpad_rounded, 'label': 'חייגן', 'idx': 1},
      {'icon': Icons.contacts_rounded, 'label': 'אנשי קשר', 'idx': 2},
      {'icon': Icons.settings_rounded, 'label': 'הגדרות', 'idx': 3},
    ];

    return Focus(
      onKeyEvent: _handleHardwareDigitKey,
      child: Scaffold(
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
          child: SafeArea(
            child: Column(
              children: [
                if (_callState != 'idle') _buildOngoingCallBanner(),
                Expanded(child: pages[safeTab]),
              ],
            ),
          ),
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
                          Icon(item['icon'] as IconData,
                              size: 18, color: color),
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
      ),
    );
  }
}

class _ContactEditorScreen extends StatefulWidget {
  final String contactId;
  final String initialName;
  final String initialNumber;
  final String initialSecondary;
  final String initialNote;
  final String initialPhotoB64;
  final String initialGroup;
  final String initialSim;
  final Map<String, String> simLabels;
  final Future<void> Function(String number, String group, String sim)
      onSavedMeta;

  const _ContactEditorScreen({
    required this.contactId,
    required this.initialName,
    required this.initialNumber,
    required this.initialSecondary,
    required this.initialNote,
    required this.initialPhotoB64,
    required this.initialGroup,
    required this.initialSim,
    required this.simLabels,
    required this.onSavedMeta,
  });

  @override
  State<_ContactEditorScreen> createState() => _ContactEditorScreenState();
}

class _ContactEditorScreenState extends State<_ContactEditorScreen> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _numCtrl;
  late final TextEditingController _secCtrl;
  late final TextEditingController _noteCtrl;
  late String _photoB64;
  late String _group;
  late String _sim;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.initialName);
    _numCtrl = TextEditingController(text: widget.initialNumber);
    _secCtrl = TextEditingController(text: widget.initialSecondary);
    _noteCtrl = TextEditingController(text: widget.initialNote);
    _photoB64 = widget.initialPhotoB64;
    _group = widget.initialGroup;
    _sim = widget.initialSim;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _numCtrl.dispose();
    _secCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    try {
      final b64 = await kCall.invokeMethod<String>('pickContactPhoto') ?? '';
      if (b64.isNotEmpty && mounted) {
        setState(() => _photoB64 = b64);
      }
    } catch (_) {}
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    final number = normalizePhone(_numCtrl.text);
    final secondary = normalizePhone(_secCtrl.text);
    final note = _noteCtrl.text.trim();
    if (name.isEmpty || number.isEmpty) return;

    setState(() => _saving = true);
    await widget.onSavedMeta(number, _group, _sim);
    try {
      await kCall.invokeMethod('upsertContact', {
        'id': widget.contactId,
        'name': name,
        'number': number,
        'secondaryNumber': secondary,
        'note': note,
        'photoB64': _photoB64,
      });
    } catch (_) {}
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final photoBytes = tryDecodeB64(_photoB64);
    final previewName =
        _nameCtrl.text.trim().isEmpty ? 'איש קשר' : _nameCtrl.text.trim();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFF04070D),
        appBar: AppBar(
          backgroundColor: const Color(0xFF081222),
          title: Text(
            widget.contactId.isEmpty ? 'איש קשר חדש' : 'עריכת איש קשר',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
          ),
          actions: [
            TextButton(
              onPressed: _saving ? null : _save,
              child: const Text(
                'שמור',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                  color: Color(0xFF38BDF8),
                ),
              ),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            Center(
              child: ContactAvatar(
                name: previewName,
                photoBytes: photoBytes,
                size: 92,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TextButton.icon(
                  onPressed: _pickPhoto,
                  icon: const Icon(Icons.photo_library_outlined, size: 18),
                  label: Text(
                    photoBytes == null ? 'הוסף תמונה' : 'החלף תמונה',
                  ),
                ),
                if (photoBytes != null)
                  TextButton.icon(
                    onPressed: () => setState(() => _photoB64 = ''),
                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                    label: const Text('הסר תמונה'),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _nameCtrl,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'שם מלא',
                filled: true,
                fillColor: Color(0xB80D1321),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _numCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'מספר טלפון ראשי',
                filled: true,
                fillColor: Color(0xB80D1321),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _secCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'מספר נוסף (אופציונלי)',
                filled: true,
                fillColor: Color(0xB80D1321),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _noteCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'הערה',
                filled: true,
                fillColor: Color(0xB80D1321),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'תווית',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: Color(0xFF38BDF8),
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              children: ['משפחה', 'עבודה', 'כולל']
                  .map(
                    (g) => ChoiceChip(
                      label: Text(g),
                      selected: _group == g,
                      onSelected: (_) => setState(() => _group = g),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 14),
            const Text(
              'כרטיס סים קבוע לאיש קשר זה',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: Color(0xFF38BDF8),
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              children: widget.simLabels.entries
                  .map(
                    (e) => ChoiceChip(
                      label: Text(e.value),
                      selected: _sim == e.key,
                      onSelected: (_) => setState(() => _sim = e.key),
                    ),
                  )
                  .toList(),
            ),
            if (widget.contactId.isNotEmpty) ...[
              const SizedBox(height: 20),
              OutlinedButton.icon(
                onPressed: () async {
                  await kCall.invokeMethod(
                    'deleteContact',
                    {'id': widget.contactId},
                  );
                  if (mounted) Navigator.pop(context, true);
                },
                icon: const Icon(Icons.delete_forever_rounded,
                    color: Color(0xFFF87171)),
                label: const Text(
                  'מחק איש קשר',
                  style: TextStyle(color: Color(0xFFFCA5A5)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
