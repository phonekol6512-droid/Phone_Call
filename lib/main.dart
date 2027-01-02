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

String fmtCallTimestamp(int ms, String lang) {
  if (ms <= 0) return '';
  final dt = DateTime.fromMillisecondsSinceEpoch(ms);
  final now = DateTime.now();
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  final sameDay =
      dt.year == now.year && dt.month == now.month && dt.day == now.day;
  if (sameDay) {
    final today = lang == 'en' ? 'Today' : (lang == 'yi' ? 'היינט' : 'היום');
    return '$today, $hh:$mm';
  }
  return '${dt.day}/${dt.month} • $hh:$mm';
}

int _scriptBucket(String text, String sortMode) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return 3;
  final r = trimmed.runes.first;
  final isHeb = (r >= 0x0590 && r <= 0x05FF);
  final isEng = (r >= 0x41 && r <= 0x5A) || (r >= 0x61 && r <= 0x7A);
  final isDig = (r >= 0x30 && r <= 0x39);
  if (sortMode == 'en') {
    if (isEng) return 0;
    if (isHeb) return 1;
    if (isDig) return 2;
    return 3;
  }
  if (sortMode == 'num') {
    if (isDig) return 0;
    if (isHeb) return 1;
    if (isEng) return 2;
    return 3;
  }
  if (isHeb) return 0;
  if (isEng) return 1;
  if (isDig) return 2;
  return 3;
}

const Map<String, Map<String, String>> kI18n = {
  'he': {
    'logs': 'יומן',
    'dialer': 'חייגן',
    'contacts': 'אנשי קשר',
    'settings': 'הגדרות',
    'dial': 'חייג',
    'paste': 'הדבק',
    'save': 'שמור',
    'new': 'חדש',
    'searchHint': 'חיפוש איש קשר או מספר...',
    'typeNumber': 'הקישו מספר או שם',
    'noLogs': 'אין רשומות שיחה להצגה',
    'noContacts': 'לא נמצאו אנשי קשר',
    'incoming': 'שיחה נכנסת...',
    'dialing': 'מחייג...',
    'holding': 'שיחה בהמתנה',
    'answer': 'ענה',
    'hangup': 'נתק',
    'backToMenu': 'לתפריט',
    'mute': 'השתק',
    'muted': 'מושתק',
    'keypad': 'מקשים',
    'hold': 'החזקה',
    'resume': 'המשך',
    'addCall': 'הוסף שיחה',
    'record': 'הקלטה',
    'stopRec': 'עצור',
    'swap': 'החלף',
    'merge': 'מזג',
    'langTitle': 'שפת הממשק',
    'sortTitle': 'סדר מיון אנשי קשר',
  },
  'yi': {
    'logs': 'לאג',
    'dialer': 'קלינגער',
    'contacts': 'קאנטאקטן',
    'settings': 'איינשטעלונגען',
    'dial': 'רוף',
    'paste': 'אריינקלעבן',
    'save': 'היטן',
    'new': 'ניי',
    'searchHint': 'זוך נאמען אדער נומער...',
    'typeNumber': 'קלאפט איין נומער אדער נאמען',
    'noLogs': 'נישטא קיין רופן צו ווייזן',
    'noContacts': 'נישט געפונען קיין קאנטאקטן',
    'incoming': 'אריינקומענדיגער רוף...',
    'dialing': 'רופט...',
    'holding': 'אויף ווארטן',
    'answer': 'ענטפער',
    'hangup': 'אפהאקן',
    'backToMenu': 'צום מעניו',
    'mute': 'שטיל',
    'muted': 'פארשטילט',
    'keypad': 'קנעפלעך',
    'hold': 'ווארטן',
    'resume': 'ווייטער',
    'addCall': 'לייג צו רוף',
    'record': 'רעקארדירן',
    'stopRec': 'שטעל אפ',
    'swap': 'טוישן',
    'merge': 'פאראייניגן',
    'langTitle': 'שפראך',
    'sortTitle': 'סדר פון קאנטאקטן',
  },
  'en': {
    'logs': 'Recents',
    'dialer': 'Keypad',
    'contacts': 'Contacts',
    'settings': 'Settings',
    'dial': 'Call',
    'paste': 'Paste',
    'save': 'Save',
    'new': 'New',
    'searchHint': 'Search name or number...',
    'typeNumber': 'Enter number or name',
    'noLogs': 'No call history',
    'noContacts': 'No contacts found',
    'incoming': 'Incoming call...',
    'dialing': 'Calling...',
    'holding': 'On hold',
    'answer': 'Answer',
    'hangup': 'End',
    'backToMenu': 'Minimize',
    'mute': 'Mute',
    'muted': 'Muted',
    'keypad': 'Keypad',
    'hold': 'Hold',
    'resume': 'Resume',
    'addCall': 'Add call',
    'record': 'Record',
    'stopRec': 'Stop',
    'swap': 'Swap',
    'merge': 'Merge',
    'langTitle': 'App language',
    'sortTitle': 'Contact sort order',
  },
};

String tr(String lang, String key) =>
    kI18n[lang]?[key] ?? kI18n['he']?[key] ?? key;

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

final Map<int, Uint8List> _b64Cache = <int, Uint8List>{};

Uint8List? tryDecodeB64(dynamic raw) {
  final s = (raw ?? '').toString().trim();
  if (s.isEmpty) return null;
  final key = s.hashCode;
  final hit = _b64Cache[key];
  if (hit != null) return hit;
  try {
    final bytes = base64Decode(s);
    if (_b64Cache.length > 80) _b64Cache.clear();
    _b64Cache[key] = bytes;
    return bytes;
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
  static final ValueNotifier<bool> showKeyRing = ValueNotifier<bool>(false);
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
          showKeyRing.value = true;
          widget.onActivate();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: ValueListenableBuilder<bool>(
        valueListenable: showKeyRing,
        builder: (_, ringOn, child) => Container(
          margin: widget.margin,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            border: Border.all(
              color: (_focused && ringOn)
                  ? const Color(0xFF38BDF8)
                  : Colors.transparent,
              width: (_focused && ringOn) ? 2.0 : 0,
            ),
          ),
          child: child,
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
            onTap: () {
              showKeyRing.value = false;
              widget.onActivate();
            },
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
    ).createShader(Rect.fromCircle(center: c, radius: 24 * s));

    canvas.drawCircle(c, 26 * s, Paint()..color = const Color(0xFF091224));
    canvas.drawCircle(
      c,
      25 * s,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6 * s
        ..shader = grad,
    );

    final tp = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: String.fromCharCode(Icons.call_rounded.codePoint),
        style: TextStyle(
          fontFamily: Icons.call_rounded.fontFamily,
          package: Icons.call_rounded.fontPackage,
          fontSize: 28 * s,
          color: active ? const Color(0xFF38BDF8) : const Color(0xFF94A3B8),
        ),
      ),
    )..layout();
    tp.paint(canvas, Offset(c.dx - tp.width / 2, c.dy - tp.height / 2));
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

class _DialerHomePageState extends State<DialerHomePage>
    with WidgetsBindingObserver {
  final _contactSearchCtrl = TextEditingController();
  final _blockRuleCtrl = TextEditingController();

  static const _simLabels = <String, String>{
    'ask': 'שאל בכל שיחה',
    'sim1': 'סים 1 קבוע',
    'sim2': 'סים 2 קבוע',
  };
  static const _langLabels = <String, String>{
    'he': 'עברית',
    'yi': 'יידיש (אידיש)',
    'en': 'English',
  };
  static const _sortLabels = <String, String>{
    'he': 'עברית תחילה',
    'en': 'אנגלית תחילה',
    'num': 'ספרות תחילה',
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
  int _tab = 0;
  bool _inAboutSubpage = false;
  bool _inBlockSubpage = false;
  bool _loading = false;
  bool _isDefaultDialer = false;

  String _lang = 'he';
  String _sortMode = 'he';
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
  bool _shakeSilence = false;

  List<Map<String, dynamic>> _contacts = [];
  List<Map<String, dynamic>> _callLogs = [];
  Set<String> _favNumbers = {};
  List<String> _blockedRules = [];
  Map<String, String> _speedDial = {};
  Map<String, String> _contactSim = {};
  Map<String, String> _contactGroup = {};
  String _lastDialed = '';
  String _focusedLogNum = '';
  String _focusedLogName = '';
  bool _inCallPadOpen = false;
  String _inCallDigits = '';

  String _callState = 'idle';
  bool _callMinimized = false;
  String _liveNumber = '';
  String _liveName = '';
  Uint8List? _livePhoto;
  int _liveDurationSec = 0;
  bool _muted = false;
  String _audioRoute = 'earpiece';
  List<String> _btDevices = [];
  String _activeBtName = '';
  bool _onHold = false;
  bool _hasWaitingCall = false;
  bool _recording = false;
  int _recordSec = 0;
  Timer? _callTicker;
  Timer? _autoSyncTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    kCall.setMethodCallHandler((call) async {
      if (call.method == 'onRemoteCommand') {
        await _handleRemoteCommand((call.arguments ?? '').toString());
      } else if (call.method == 'onCallStateChanged') {
        _applyLiveCallMap(
          Map<String, dynamic>.from((call.arguments as Map?) ?? {}),
        );
      }
    });
    _boot();
    _autoSyncTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      if (mounted && _callState == 'idle') {
        unawaited(_refreshPhoneData(silent: true));
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_restoreLiveCallSnapshot());
      unawaited(_refreshPhoneData(silent: true));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _callTicker?.cancel();
    _autoSyncTimer?.cancel();
    _contactSearchCtrl.dispose();
    _blockRuleCtrl.dispose();
    super.dispose();
  }

  Future<void> _restoreLiveCallSnapshot() async {
    try {
      final snap =
          await kCall.invokeMapMethod<String, dynamic>('getLiveCallSnapshot');
      if (snap != null && (snap['state'] ?? 'idle').toString() != 'idle') {
        _applyLiveCallMap(snap);
      }
    } catch (_) {}
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _boot() async {
    final p = await SharedPreferences.getInstance();
    _prefs = p;
    _lang = p.getString('pc_lang') ?? 'he';
    _sortMode = p.getString('pc_sort') ?? 'he';
    _simPref = p.getString('pc_sim') ?? 'ask';
    _deviceTier = p.getString('pc_tier') ?? 'half_touch';
    _ttsMode = p.getString('pc_tts_mode') ?? 'incoming';
    _blockMode = p.getString('pc_block_mode') ?? 'reject';
    _blockHidden = p.getBool('pc_block_hidden') ?? false;
    _pauseMusicOnCall = p.getBool('pc_pause_music') ?? true;
    _shakeSilence = p.getBool('pc_shake_silence') ?? false;
    _lastDialed = p.getString('pc_last_dialed') ?? '';
    _favNumbers = (p.getStringList('pc_favs') ?? []).toSet();
    _blockedRules = p.getStringList('pc_blocked') ?? [];
    _speedDial = _decodeStringMap(p.getString('pc_speed_dial'));
    _contactSim = _decodeStringMap(p.getString('pc_contact_sim'));
    _contactGroup = _decodeStringMap(p.getString('pc_contact_group'));
    if (mounted) setState(() => _loading = true);
    await _syncNativeRules();
    await _refreshPhoneData();
    await _restoreLiveCallSnapshot();
    await _exportStateToLauncher();
  }

  Map<String, String> _decodeStringMap(String? raw) {
    final out = <String, String>{};
    if (raw == null || raw.isEmpty) return out;
    try {
      (jsonDecode(raw) as Map).forEach((k, v) => out[k.toString()] = v.toString());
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
        'externalLink': true,
      });
      if (isDef != null) _isDefaultDialer = isDef;
    } catch (_) {}
  }

  void _applyLiveCallMap(Map<String, dynamic> map) {
    final nextState = (map['state'] ?? 'idle').toString();
    final numStr = (map['number'] ?? '').toString();
    final contact = _findContactByNumber(numStr);
    final incomingName = (map['name'] ?? '').toString().trim();
    final contactName = (contact?['name'] ?? '').toString().trim();
    final isConf = map['isConference'] == true;
    final resolvedName = isConf
        ? 'שיחת ועידה'
        : (contactName.isNotEmpty
            ? contactName
            : (incomingName.isNotEmpty
                ? incomingName
                : (numStr.isEmpty ? 'מספר חסוי' : numStr)));
    final photo =
        tryDecodeB64(map['photoB64']) ?? tryDecodeB64(contact?['photoB64']);
    final btList = ((map['btDevices'] as List?) ?? [])
        .map((e) => e.toString())
        .where((e) => e.isNotEmpty)
        .toList();

    _callTicker?.cancel();
    if (nextState == 'active') {
      final startedAt = (map['startedAtMs'] as int?) ?? 0;
      if (startedAt > 0) {
        _liveDurationSec =
            ((DateTime.now().millisecondsSinceEpoch - startedAt) ~/ 1000)
                .clamp(0, 86400);
      }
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
      _inCallDigits = '';
      unawaited(_refreshPhoneData(silent: true));
    }

    if (mounted) {
      setState(() {
        if (_callState == 'idle' && nextState != 'idle') _callMinimized = false;
        _callState = nextState;
        _liveNumber = numStr;
        _liveName = resolvedName;
        _livePhoto = photo;
        _muted = map['muted'] == true;
        _audioRoute = (map['audioRoute'] ?? _audioRoute).toString();
        _btDevices = btList;
        _activeBtName =
            (map['activeBtName'] ?? (btList.isNotEmpty ? btList.first : ''))
                .toString();
        _onHold = nextState == 'holding';
        _hasWaitingCall = map['hasWaiting'] == true;
      });
    }
    unawaited(_exportStateToLauncher());
  }

  Future<void> _refreshPhoneData({bool silent = false}) async {
    try {
      final data = await kCall.invokeMapMethod<String, dynamic>('loadPhoneData');
      if (data != null) {
        _contacts = ((data['contacts'] as List?) ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        _callLogs = ((data['logs'] as List?) ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        _isDefaultDialer = data['isDefaultDialer'] == true;
        if (_callState != 'idle' && _liveNumber.isNotEmpty) {
          final matchName = _nameForNumber(_liveNumber);
          if (matchName.isNotEmpty) _liveName = matchName;
        }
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
      (_findContactByNumber(number)?['name'] ?? '').toString().trim();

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
        'remoteLinked': true,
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
            ? 'מחייג ל$display'
            : '',
      });
    } catch (_) {
      _toast('לא ניתן לבצע חיוג במכשיר זה');
    }
  }

  Future<void> _handleRemoteCommand(String raw) async {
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
        textDirection: _lang == 'en' ? TextDirection.ltr : TextDirection.rtl,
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
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: Color(0xFF94A3B8),
                  ),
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
                        horizontal: 12,
                        vertical: 10,
                      ),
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
                            const Icon(
                              Icons.check_rounded,
                              size: 18,
                              color: Color(0xFF38BDF8),
                            ),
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

  Future<void> _openInCallKeypadSheet() async {
    final pressed = ValueNotifier<String>(_inCallDigits);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF0B1222),
      isScrollControlled: true,
      builder: (ctx) => Directionality(
        textDirection: _lang == 'en' ? TextDirection.ltr : TextDirection.rtl,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 14),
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
                            val.isEmpty ? tr(_lang, 'keypad') : val,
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
                const SizedBox(height: 8),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: _keypad.length,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      mainAxisSpacing: 6,
                      crossAxisSpacing: 6,
                      childAspectRatio: 1.85,
                    ),
                    itemBuilder: (_, idx) {
                      final k = _keypad[idx];
                      final d = k['d']!;
                      return _GlowFocus(
                        radius: 14,
                        onActivate: () {
                          _inCallDigits = '$_inCallDigits$d';
                          pressed.value = _inCallDigits;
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
                                ),
                              ),
                              if (k['sub']!.isNotEmpty)
                                Text(
                                  k['sub']!,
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
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: active ? const Color(0x2B38BDF8) : const Color(0xC8111827),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: active ? const Color(0x8838BDF8) : const Color(0x2BFFFFFF),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(fontSize: 11.2, fontWeight: FontWeight.w700, color: color),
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
                  Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                  Text(
                    '$subtitle • $valueLabel',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: Color(0xFF7DD3FC)),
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
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF38BDF8)),
          ),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    );
  }

  Future<void> _openContactPreviewSheet(Map<String, dynamic> c) async {
    final name = (c['name'] ?? '').toString();
    final numStr = (c['number'] ?? '').toString();
    final sec = (c['secondaryNumber'] ?? '').toString();
    final note = (c['note'] ?? '').toString();
    final norm = normalizePhone(numStr);
    final grp = _contactGroup[norm] ?? 'ללא תווית';
    final sim = _simLabels[_contactSim[norm] ?? 'ask'] ?? 'שאל בכל שיחה';
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF0B1222),
      isScrollControlled: true,
      builder: (ctx) => Directionality(
        textDirection: _lang == 'en' ? TextDirection.ltr : TextDirection.rtl,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    ContactAvatar(name: name, photoBytes: tryDecodeB64(c['photoB64']), size: 56),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                          Text(numStr, style: const TextStyle(fontSize: 13, color: Color(0xFF7DD3FC))),
                          if (sec.isNotEmpty)
                            Text('נוסף: $sec', style: const TextStyle(fontSize: 11.5, color: Color(0xFF94A3B8))),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text('תווית: $grp • סים: $sim', style: const TextStyle(fontSize: 11.5, color: Color(0xFF94A3B8))),
                if (note.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('הערה: $note', style: const TextStyle(fontSize: 12, color: Color(0xFFE2E8F0))),
                  ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _pill(icon: Icons.call_rounded, label: tr(_lang, 'dial'), active: true, onTap: () {
                      Navigator.pop(ctx);
                      _placeCall(numStr, label: name);
                    }),
                    _pill(icon: Icons.edit_rounded, label: 'עריכה והתאמה', onTap: () {
                      Navigator.pop(ctx);
                      _openContactEditorPage(
                        contactId: (c['id'] ?? '').toString(),
                        initialName: name,
                        initialNumber: numStr,
                        initialSecondary: sec,
                        initialNote: note,
                        initialPhotoB64: (c['photoB64'] ?? '').toString(),
                      );
                    }),
                    _pill(icon: Icons.content_copy_rounded, label: 'העתק מספר', onTap: () async {
                      await Clipboard.setData(ClipboardData(text: numStr));
                      if (ctx.mounted) Navigator.pop(ctx);
                      _toast('המספר הועתק');
                    }),
                  ],
                ),
              ],
            ),
          ),
        ),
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
            await _prefs?.setString('pc_contact_group', jsonEncode(_contactGroup));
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
    final freshName = (contact?['name'] ?? '').toString().trim();
    final title = freshName.isNotEmpty
        ? freshName
        : (rawName.isNotEmpty ? rawName : (numStr.isEmpty ? 'מספר חסוי' : numStr));
    final history = _callLogs.where((l) => normalizePhone((l['number'] ?? '').toString()) == norm).take(12).toList();
    final allowSms = _deviceTier != 'kosher' && numStr.isNotEmpty;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF0B1222),
      isScrollControlled: true,
      builder: (ctx) => Directionality(
        textDirection: _lang == 'en' ? TextDirection.ltr : TextDirection.rtl,
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    ContactAvatar(name: title, photoBytes: tryDecodeB64(contact?['photoB64']), size: 48),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900)),
                          if (numStr.isNotEmpty)
                            Text(numStr, style: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8))),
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
                      _pill(icon: Icons.call_rounded, label: tr(_lang, 'dial'), active: true, onTap: () {
                        Navigator.pop(ctx);
                        _placeCall(numStr, label: title);
                      }),
                    if (allowSms)
                      _pill(icon: Icons.sms_outlined, label: 'הודעת SMS', onTap: () {
                        Navigator.pop(ctx);
                        kCall.invokeMethod('openUrl', {'url': 'sms:$numStr'});
                      }),
                    if (numStr.isNotEmpty)
                      _pill(
                        icon: contact == null ? Icons.person_add_alt_1_rounded : Icons.edit_rounded,
                        label: contact == null ? 'שמור איש קשר' : 'ערוך איש קשר',
                        onTap: () {
                          Navigator.pop(ctx);
                          _openContactEditorPage(
                            contactId: (contact?['id'] ?? '').toString(),
                            initialName: (contact?['name'] ?? rawName).toString(),
                            initialNumber: numStr,
                            initialSecondary: (contact?['secondaryNumber'] ?? '').toString(),
                            initialNote: (contact?['note'] ?? '').toString(),
                            initialPhotoB64: (contact?['photoB64'] ?? '').toString(),
                          );
                        },
                      ),
                    if (norm.isNotEmpty)
                      _pill(icon: Icons.content_copy_rounded, label: 'העתק מספר', onTap: () async {
                        await Clipboard.setData(ClipboardData(text: numStr));
                        if (ctx.mounted) Navigator.pop(ctx);
                        _toast('המספר הועתק');
                      }),
                    if (norm.isNotEmpty)
                      _pill(icon: Icons.block_rounded, label: 'חסום מספר', onTap: () async {
                        if (!_blockedRules.contains(norm)) {
                          _blockedRules.add(norm);
                          await _prefs?.setStringList('pc_blocked', _blockedRules);
                          await _syncNativeRules();
                        }
                        if (ctx.mounted) Navigator.pop(ctx);
                        _toast('המספר נוסף לרשימת החסימה');
                      }),
                  ],
                ),
                const SizedBox(height: 12),
                const Text('פירוט שיחות קודמות', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF38BDF8))),
                const SizedBox(height: 6),
                ...history.map((h) {
                  final t = (h['type'] ?? '').toString();
                  final kind = t == 'missed' ? 'לא נענתה' : (t == 'incoming' ? 'נכנסת' : 'יוצאת');
                  return Container(
                    margin: const EdgeInsets.only(bottom: 5),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(color: const Color(0xB8111827), borderRadius: BorderRadius.circular(12)),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '$kind • ${fmtCallTimestamp((h['date'] as int?) ?? 0, _lang)}',
                            style: TextStyle(fontSize: 11.8, color: t == 'missed' ? const Color(0xFFFCA5A5) : const Color(0xFFE2E8F0)),
                          ),
                        ),
                        Text(fmtCallDuration((h['duration'] as int?) ?? 0), style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8))),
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
          try { await kCall.invokeMethod('deleteContact', {'id': id}); } catch (_) {}
        }
      } else {
        seen[norm] = c;
      }
    }
    await _refreshPhoneData();
    _toast(removed == 0 ? 'לא נמצאו כפילויות באנשי הקשר' : 'מוזגו $removed כפילויות בהצלחה');
  }

  Widget _buildDockedCallPlayerBar() {
    final isRinging = _callState == 'ringing';
    final displayTitle = _liveName.isNotEmpty ? _liveName : (_liveNumber.isNotEmpty ? _liveNumber : 'מספר חסוי');
    return _GlowFocus(
      margin: const EdgeInsets.fromLTRB(6, 2, 6, 2),
      radius: 15,
      onActivate: () => setState(() => _callMinimized = false),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(15),
          gradient: const LinearGradient(colors: [Color(0xEE0B2942), Color(0xEE091526)]),
          border: Border.all(color: isRinging ? const Color(0xAA10B981) : const Color(0x7738BDF8)),
        ),
        child: Row(
          children: [
            ContactAvatar(name: displayTitle, photoBytes: _livePhoto, size: 36),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w900, color: Colors.white)),
                  Text(
                    isRinging ? tr(_lang, 'incoming') : fmtCallDuration(_liveDurationSec),
                    style: TextStyle(fontSize: 10.5, color: isRinging ? const Color(0xFF6EE7B7) : const Color(0xFF7DD3FC)),
                  ),
                ],
              ),
            ),
            if (isRinging) ...[
              _GlowFocus(
                radius: 18,
                onActivate: () => kCall.invokeMethod('callAction', {'action': 'answer'}),
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFF10B981)),
                  child: const Icon(Icons.call_rounded, size: 18, color: Colors.white),
                ),
              ),
              const SizedBox(width: 6),
            ],
            _GlowFocus(
              radius: 18,
              onActivate: () => kCall.invokeMethod('callAction', {'action': 'hangup'}),
              child: Container(
                width: 34,
                height: 34,
                decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFFEF4444)),
                child: const Icon(Icons.call_end_rounded, size: 18, color: Colors.white),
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
    final displayTitle = _liveName.isNotEmpty ? _liveName : (_liveNumber.isNotEmpty ? _liveNumber : 'מספר חסוי');
    final statusText = isRinging
        ? tr(_lang, 'incoming')
        : (_callState == 'dialing'
            ? tr(_lang, 'dialing')
            : (_onHold
                ? tr(_lang, 'holding')
                : (_recording
                    ? '${fmtCallDuration(_liveDurationSec)} • ${fmtCallDuration(_recordSec)}'
                    : fmtCallDuration(_liveDurationSec))));
    const textShadows = <Shadow>[Shadow(color: Color(0xEE000000), blurRadius: 10, offset: Offset(0, 2))];
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (_livePhoto != null && _livePhoto!.isNotEmpty) ...[
            Image.memory(_livePhoto!, fit: BoxFit.cover, width: double.infinity, height: double.infinity, gaplessPlayback: true),
            BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 2.5, sigmaY: 2.5),
              child: Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0.0, 0.35, 0.68, 1.0],
                    colors: [Color(0x9E04070D), Color(0x2804070D), Color(0x7004070D), Color(0xDD04070D)],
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
                  colors: [tint.withValues(alpha: 0.72), const Color(0xFF06101E), const Color(0xFF04070D)],
                ),
              ),
            ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _pill(icon: Icons.keyboard_arrow_down_rounded, label: tr(_lang, 'backToMenu'), onTap: () => setState(() => _callMinimized = true)),
                      _pill(
                        icon: _audioRouteIcon,
                        label: _audioRouteLabel,
                        active: _audioRoute != 'earpiece',
                        onTap: () => _pickOptionSheet<String>(
                          title: 'יציאת שמע בשיחה',
                          subtitle: 'אפרכסת, רמקול או אוזניות בלוטוס',
                          options: [
                            const MapEntry('earpiece', 'אפרכסת'),
                            const MapEntry('speaker', 'רמקול'),
                            ..._btDevices.map((d) => MapEntry('bt:$d', 'בלוטוס • $d')),
                          ],
                          currentValue: _audioRoute,
                          onSelected: (v) async {
                            if (v.startsWith('bt:')) {
                              final dev = v.substring(3);
                              _audioRoute = 'bluetooth';
                              _activeBtName = dev;
                              await kCall.invokeMethod('callAction', {'action': 'audioRoute', 'route': 'bluetooth', 'device': dev});
                            } else {
                              _audioRoute = v;
                              await kCall.invokeMethod('callAction', {'action': 'audioRoute', 'route': v});
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(color: const Color(0x7804070D), borderRadius: BorderRadius.circular(14)),
                    child: Column(
                      children: [
                        Text(statusText, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Color(0xFFE0F2FE), shadows: textShadows)),
                        const SizedBox(height: 2),
                        Text(displayTitle, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900, color: Colors.white, shadows: textShadows)),
                        if (_liveNumber.isNotEmpty && _liveNumber != displayTitle)
                          Text(_liveNumber, style: const TextStyle(fontSize: 12, color: Color(0xFFF1F5F9), shadows: textShadows)),
                      ],
                    ),
                  ),
                  const Spacer(),
                  if (!isRinging)
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      alignment: WrapAlignment.center,
                      children: [
                        _pill(icon: _muted ? Icons.mic_off_rounded : Icons.mic_rounded, label: _muted ? tr(_lang, 'muted') : tr(_lang, 'mute'), active: _muted, onTap: () {
                          setState(() => _muted = !_muted);
                          kCall.invokeMethod('callAction', {'action': 'mute', 'value': _muted});
                        }),
                        _pill(icon: Icons.dialpad_rounded, label: tr(_lang, 'keypad'), onTap: _openInCallKeypadSheet),
                        _pill(icon: Icons.pause_rounded, label: _onHold ? tr(_lang, 'resume') : tr(_lang, 'hold'), active: _onHold, onTap: () {
                          setState(() => _onHold = !_onHold);
                          kCall.invokeMethod('callAction', {'action': 'hold', 'value': _onHold});
                        }),
                        _pill(icon: Icons.add_call, label: tr(_lang, 'addCall'), onTap: () => setState(() {
                          _callMinimized = true;
                          _tab = 1;
                        })),
                        _pill(icon: _recording ? Icons.stop_circle_outlined : Icons.fiber_manual_record_rounded, label: _recording ? tr(_lang, 'stopRec') : tr(_lang, 'record'), active: _recording, onTap: () async {
                          final next = !_recording;
                          final ok = await kCall.invokeMethod<bool>('callAction', {'action': 'record', 'value': next, 'label': displayTitle}) ?? false;
                          if (mounted) {
                            setState(() {
                              _recording = next && ok;
                              if (!_recording) _recordSec = 0;
                            });
                          }
                        }),
                        if (_hasWaitingCall) ...[
                          _pill(icon: Icons.swap_calls_rounded, label: tr(_lang, 'swap'), active: true, onTap: () => kCall.invokeMethod('callAction', {'action': 'swap'})),
                          _pill(icon: Icons.call_merge_rounded, label: tr(_lang, 'merge'), active: true, onTap: () => kCall.invokeMethod('callAction', {'action': 'merge'})),
                        ],
                      ],
                    ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _GlowFocus(
                        radius: 28,
                        onActivate: () => kCall.invokeMethod('callAction', {'action': 'hangup'}),
                        child: Container(
                          width: 56,
                          height: 56,
                          decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFFEF4444)),
                          child: const Icon(Icons.call_end_rounded, size: 28, color: Colors.white),
                        ),
                      ),
                      if (isRinging)
                        _SlideToAnswerBar(onAnswer: () => kCall.invokeMethod('callAction', {'action': 'answer'})),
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
        : _callLogs.where((l) => (l['type'] ?? '').toString() == _logFilter).toList();
    final grouped = <Map<String, dynamic>>[];
    for (final item in filtered) {
      final norm = normalizePhone((item['number'] ?? '').toString());
      if (grouped.isNotEmpty && normalizePhone((grouped.last['number'] ?? '').toString()) == norm) {
        grouped.last['count'] = ((grouped.last['count'] as int?) ?? 1) + 1;
      } else {
        grouped.add({...item, 'count': 1});
      }
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          child: Row(
            children: [
              PhoneKolCallBadge(size: 34, active: true),
              const SizedBox(width: 8),
              _pill(
                icon: Icons.filter_list_rounded,
                label: '${tr(_lang, 'logs')}: ${_logFilterLabels[_logFilter]}',
                active: _logFilter != 'all',
                onTap: () => _pickOptionSheet<String>(
                  title: tr(_lang, 'logs'),
                  subtitle: 'בחרו אילו שיחות להציג',
                  options: _logFilterLabels.entries.toList(),
                  currentValue: _logFilter,
                  onSelected: (v) => _logFilter = v,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: grouped.isEmpty
              ? Center(child: Text(tr(_lang, 'noLogs'), style: const TextStyle(color: Color(0xFF94A3B8))))
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                  itemCount: grouped.length,
                  itemBuilder: (_, idx) {
                    final item = grouped[idx];
                    final numStr = (item['number'] ?? '').toString();
                    final contact = _findContactByNumber(numStr);
                    final rawName = (item['name'] ?? '').toString();
                    final freshName = (contact?['name'] ?? '').toString().trim();
                    final title = freshName.isNotEmpty
                        ? freshName
                        : (rawName.isNotEmpty ? rawName : (numStr.isEmpty ? 'מספר חסוי' : numStr));
                    final count = (item['count'] as int?) ?? 1;
                    final type = (item['type'] ?? '').toString();
                    return _GlowFocus(
                      margin: const EdgeInsets.only(bottom: 7),
                      radius: 14,
                      onActivate: () {
                        _focusedLogNum = numStr;
                        _focusedLogName = title;
                        _openLogDetailsSheet(item);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(color: const Color(0xB80D1321), borderRadius: BorderRadius.circular(14)),
                        child: Row(
                          children: [
                            ContactAvatar(name: title, photoBytes: tryDecodeB64(contact?['photoB64']), size: 38),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    count > 1 ? '$title ($count)' : title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontWeight: FontWeight.w800, color: type == 'missed' ? const Color(0xFFFCA5A5) : Colors.white),
                                  ),
                                  Text(fmtCallTimestamp((item['date'] as int?) ?? 0, _lang), style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8))),
                                ],
                              ),
                            ),
                            if (numStr.isNotEmpty)
                              IconButton(
                                icon: const Icon(Icons.call_rounded, size: 19, color: Color(0xFF10B981)),
                                onPressed: () {
                                  _focusedLogNum = numStr;
                                  _focusedLogName = title;
                                  _placeCall(numStr, label: title);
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

  Widget _buildDialerTab() {
    final matches = _dial.isEmpty
        ? <Map<String, dynamic>>[]
        : _contacts
            .where((c) {
              final numNorm = normalizePhone((c['number'] ?? '').toString());
              final name = (c['name'] ?? '').toString();
              return numNorm.contains(_dial) || nameToDigits(name).contains(_dial) || name.toLowerCase().contains(_dial.toLowerCase());
            })
            .take(3)
            .toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      children: [
        Row(
          children: [
            PhoneKolCallBadge(size: 36, active: _dial.isNotEmpty),
            const SizedBox(width: 10),
            Expanded(
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  _dial.isEmpty ? tr(_lang, 'typeNumber') : _dial,
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: _dial.isEmpty ? 14 : 26, fontWeight: FontWeight.w900, color: _dial.isEmpty ? const Color(0xFF94A3B8) : Colors.white),
                ),
              ),
            ),
            if (_dial.isNotEmpty)
              _GlowFocus(
                radius: 14,
                onActivate: () => setState(() => _dial = _dial.substring(0, _dial.length - 1)),
                onLongActivate: () => setState(() => _dial = ''),
                child: const Padding(
                  padding: EdgeInsets.all(8),
                  child: Icon(Icons.backspace_outlined, size: 20, color: Color(0xFFCBD5E1)),
                ),
              ),
          ],
        ),
        ...matches.map(
          (m) => _GlowFocus(
            margin: const EdgeInsets.only(top: 5),
            radius: 12,
            onActivate: () => _placeCall((m['number'] ?? '').toString(), label: (m['name'] ?? '').toString()),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(color: const Color(0x2038BDF8), borderRadius: BorderRadius.circular(12)),
              child: Text('${m['name']} • ${m['number']}', maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Directionality(
          textDirection: TextDirection.ltr,
          child: GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _keypad.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 6, crossAxisSpacing: 6, childAspectRatio: 1.75),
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
                  decoration: BoxDecoration(color: const Color(0xB80D1321), borderRadius: BorderRadius.circular(14)),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(digit, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                      if (k['sub']!.isNotEmpty)
                        Text(k['sub']!, style: const TextStyle(fontSize: 8.5, color: Color(0xFF94A3B8))),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (_dial.isNotEmpty) ...[
              _pill(icon: Icons.person_add_alt_1_rounded, label: tr(_lang, 'save'), onTap: () => _openContactEditorPage(initialNumber: _dial)),
              const SizedBox(width: 8),
            ],
            _pill(icon: Icons.content_paste_rounded, label: tr(_lang, 'paste'), onTap: () async {
              final data = await Clipboard.getData('text/plain');
              final clean = normalizePhone(data?.text ?? '');
              if (clean.isNotEmpty) setState(() => _dial = clean);
            }),
            const SizedBox(width: 8),
            _GlowFocus(
              radius: 28,
              onActivate: () => _placeCall(_dial),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
                decoration: BoxDecoration(color: const Color(0xFF10B981), borderRadius: BorderRadius.circular(28)),
                child: Text(tr(_lang, 'dial'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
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
      if (_selectedGroup == 'מועדפים' && !_favNumbers.contains(norm)) return false;
      if (_selectedGroup != 'הכול' && _selectedGroup != 'מועדפים' && (_contactGroup[norm] ?? '') != _selectedGroup) return false;
      if (q.isEmpty) return true;
      return '${c['name']} ${c['number']}'.toLowerCase().contains(q);
    }).toList()
      ..sort((a, b) {
        final an = (a['name'] ?? '').toString();
        final bn = (b['name'] ?? '').toString();
        final af = _favNumbers.contains(normalizePhone((a['number'] ?? '').toString()));
        final bf = _favNumbers.contains(normalizePhone((b['number'] ?? '').toString()));
        if (af != bf) return af ? -1 : 1;
        final ab = _scriptBucket(an, _sortMode);
        final bb = _scriptBucket(bn, _sortMode);
        if (ab != bb) return ab.compareTo(bb);
        return an.toLowerCase().compareTo(bn.toLowerCase());
      });
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _contactSearchCtrl,
                  onChanged: (v) => setState(() => _contactQuery = v),
                  decoration: InputDecoration(hintText: tr(_lang, 'searchHint'), isDense: true, filled: true, fillColor: const Color(0xB80D1321)),
                ),
              ),
              const SizedBox(width: 6),
              _pill(icon: Icons.person_add_alt_1_rounded, label: tr(_lang, 'new'), active: true, onTap: () => _openContactEditorPage()),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
          child: Row(
            children: [
              _pill(
                icon: Icons.label_outline_rounded,
                label: 'תווית: $_selectedGroup',
                active: _selectedGroup != 'הכול',
                onTap: () => _pickOptionSheet<String>(
                  title: 'סינון לפי תווית',
                  subtitle: 'בחרו קבוצת אנשי קשר',
                  options: _groupChoices.map((g) => MapEntry<String, String>(g, g)).toList(),
                  currentValue: _selectedGroup,
                  onSelected: (v) => _selectedGroup = v,
                ),
              ),
              const SizedBox(width: 6),
              _pill(
                icon: Icons.sort_by_alpha_rounded,
                label: _sortLabels[_sortMode] ?? 'עברית תחילה',
                onTap: () => _pickOptionSheet<String>(
                  title: tr(_lang, 'sortTitle'),
                  subtitle: 'עברית, אנגלית או ספרות תחילה',
                  options: _sortLabels.entries.toList(),
                  currentValue: _sortMode,
                  onSelected: (v) async {
                    _sortMode = v;
                    await _prefs?.setString('pc_sort', v);
                  },
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: list.isEmpty
              ? Center(child: Text(tr(_lang, 'noContacts'), style: const TextStyle(color: Color(0xFF94A3B8))))
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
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
                      onActivate: () => _openContactPreviewSheet(c),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(color: const Color(0xB80D1321), borderRadius: BorderRadius.circular(14)),
                        child: Row(
                          children: [
                            ContactAvatar(name: name, photoBytes: tryDecodeB64(c['photoB64']), size: 38),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                                  Text(numStr, style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8))),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.call_rounded, size: 19, color: Color(0xFF10B981)),
                              onPressed: () => _placeCall(numStr, label: name),
                            ),
                            IconButton(
                              icon: Icon(fav ? Icons.star_rounded : Icons.star_border_rounded, size: 19, color: fav ? const Color(0xFFF59E0B) : null),
                              onPressed: () async {
                                setState(() {
                                  if (_favNumbers.contains(norm)) {
                                    _favNumbers.remove(norm);
                                  } else {
                                    _favNumbers.add(norm);
                                  }
                                });
                                await _prefs?.setStringList('pc_favs', _favNumbers.toList());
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
          child: _pill(icon: Icons.arrow_forward_rounded, label: 'חזרה להגדרות', onTap: () => setState(() => _inBlockSubpage = false)),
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
            title: const Text('חסימת מספרים חסויים', style: TextStyle(fontSize: 13)),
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
                  decoration: const InputDecoration(hintText: 'מספר או קידומת (למשל 077)...', isDense: true, filled: true, fillColor: Color(0xFF060A14)),
                ),
              ),
              const SizedBox(width: 6),
              _pill(icon: Icons.block_rounded, label: 'חסום', active: true, onTap: () async {
                final rule = normalizePhone(_blockRuleCtrl.text);
                if (rule.isEmpty || _blockedRules.contains(rule)) return;
                _blockRuleCtrl.clear();
                setState(() => _blockedRules.add(rule));
                await _prefs?.setStringList('pc_blocked', _blockedRules);
                await _syncNativeRules();
              }),
            ],
          ),
          if (_blockedRules.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _blockedRules
                  .map((r) => _pill(icon: Icons.close_rounded, label: r, active: true, onTap: () async {
                        setState(() => _blockedRules.remove(r));
                        await _prefs?.setStringList('pc_blocked', _blockedRules);
                        await _syncNativeRules();
                      }))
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
          child: _pill(icon: Icons.arrow_forward_rounded, label: 'חזרה להגדרות', onTap: () => setState(() => _inAboutSubpage = false)),
        ),
        const SizedBox(height: 12),
        _settingsCard('אודות • פוֹן קוֹל', [
          const Text('Phone Call • גרסה 3.4 • מבית פוֹן קוֹל', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900)),
          const SizedBox(height: 8),
          const Text('האפליקציה פותחה על ידי פוֹן קוֹל — כל מה שצריך לפלאפון הכשר במקום אחד. תמיכה: phonekol6512@gmail.com', style: TextStyle(fontSize: 12.8, color: Color(0xFFCBD5E1), height: 1.5)),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _pill(icon: Icons.public_rounded, label: 'אתר פוֹן קוֹל', active: true, onTap: () => kCall.invokeMethod('openUrl', {'url': kPhoneKolSite})),
              _pill(icon: Icons.call_rounded, label: '077-301-6512', active: true, onTap: () => kCall.invokeMethod('openUrl', {'url': 'tel:0773016512'})),
            ],
          ),
        ]),
      ],
    );
  }

  Widget _buildSettingsTab() {
    if (_inAboutSubpage) return _buildAboutSubpage();
    if (_inBlockSubpage) return _buildBlockSubpage();
    final flashGlobal = _prefs?.getBool('pc_flash_call') ?? false;
    final shakeGlobal = _prefs?.getInt('pc_shake_answer') ?? 0;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Text(
          tr(_lang, 'settings'),
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 10),
        _settingsCard('שפה, מיון ורמת מכשיר', [
          _settingSelectRow(
            icon: Icons.translate_rounded,
            title: tr(_lang, 'langTitle'),
            subtitle: 'עברית / יידיש / English',
            valueLabel: _langLabels[_lang] ?? 'עברית',
            onTap: () => _pickOptionSheet<String>(
              title: tr(_lang, 'langTitle'),
              subtitle: 'בחרו שפה לממשק',
              options: _langLabels.entries.toList(),
              currentValue: _lang,
              onSelected: (v) async {
                _lang = v;
                await _prefs?.setString('pc_lang', v);
              },
            ),
          ),
          _settingSelectRow(
            icon: Icons.sort_by_alpha_rounded,
            title: tr(_lang, 'sortTitle'),
            subtitle: 'עברית, אנגלית או ספרות תחילה',
            valueLabel: _sortLabels[_sortMode] ?? 'עברית תחילה',
            onTap: () => _pickOptionSheet<String>(
              title: tr(_lang, 'sortTitle'),
              subtitle: 'קובע את סדר התצוגה באנשי הקשר',
              options: _sortLabels.entries.toList(),
              currentValue: _sortMode,
              onSelected: (v) async {
                _sortMode = v;
                await _prefs?.setString('pc_sort', v);
              },
            ),
          ),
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
        ]),
        _settingsCard('חייגן ראשי, פנס, ניעור וחסימה', [
          _settingSelectRow(
            icon: Icons.phone_in_talk_rounded,
            title: 'הגדרת Phone Call כחייגן ראשי',
            subtitle: 'מפעיל צלצול, מסך שיחה והתראות שלנו',
            valueLabel: _isDefaultDialer ? 'פעיל' : 'לחצו להגדרה',
            onTap: () async {
              await kCall.invokeMethod('requestDefaultDialer');
              await _syncNativeRules();
              if (mounted) setState(() {});
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('הבהוב פנס בכל שיחה נכנסת', style: TextStyle(fontSize: 13)),
            value: flashGlobal,
            onChanged: (v) async {
              await _prefs?.setBool('pc_flash_call', v);
              await kCall.invokeMethod('setSmartCallPrefs', {
                'flashOnCall': v,
                'shakeCount': shakeGlobal,
                'shakeSilence': _shakeSilence,
              });
              if (mounted) setState(() {});
            },
          ),
          _settingSelectRow(
            icon: Icons.vibration_rounded,
            title: 'מענה לשיחה בניעור המכשיר',
            subtitle: 'מספר ניעורים רצופים למענה אוטומטי',
            valueLabel: shakeGlobal == 0 ? 'כבוי' : shakeGlobal.toString() + ' ניעורים',
            onTap: () => _pickOptionSheet<int>(
              title: 'מענה בניעור המכשיר',
              subtitle: 'בחרו כמה ניעורים יענו לשיחה נכנסת',
              options: const [
                MapEntry(0, 'כבוי'),
                MapEntry(2, '2 ניעורים'),
                MapEntry(3, '3 ניעורים'),
                MapEntry(4, '4 ניעורים'),
              ],
              currentValue: shakeGlobal,
              onSelected: (count) async {
                await _prefs?.setInt('pc_shake_answer', count);
                await kCall.invokeMethod('setSmartCallPrefs', {
                  'flashOnCall': flashGlobal,
                  'shakeCount': count,
                  'shakeSilence': _shakeSilence,
                });
              },
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('השתקת צלצול בניעור המכשיר', style: TextStyle(fontSize: 13)),
            value: _shakeSilence,
            onChanged: (v) async {
              setState(() => _shakeSilence = v);
              await _prefs?.setBool('pc_shake_silence', v);
              await kCall.invokeMethod('setSmartCallPrefs', {
                'flashOnCall': flashGlobal,
                'shakeCount': shakeGlobal,
                'shakeSilence': v,
              });
            },
          ),
          _settingSelectRow(
            icon: Icons.block_rounded,
            title: 'רשימת חסימה ומספרים חסויים',
            subtitle: 'מספרים מלאים או קידומות שיווק',
            valueLabel: _blockedRules.length.toString() + ' כללים',
            onTap: () => setState(() => _inBlockSubpage = true),
          ),
        ]),
        _settingsCard('חיוג, סים, העתקה וגיבוי אנשי קשר', [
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
            valueLabel: _speedDial.length.toString() + ' מוגדרים',
            onTap: () => _pickOptionSheet<String>(
              title: 'בחירת מקש חיוג מהיר',
              subtitle: 'בחרו מקש לשיוך איש קשר',
              options: ['2', '3', '4', '5', '6', '7', '8', '9'].map((d) {
                final cur = _speedDial[d] ?? '';
                final lbl = cur.isNotEmpty
                    ? 'מקש ' + d + ' • ' + cur
                    : 'מקש ' + d + ' • פנוי';
                return MapEntry<String, String>(d, lbl);
              }).toList(),
              currentValue: '2',
              onSelected: (digit) async {
                if (_contacts.isEmpty) return;
                await _pickOptionSheet<String>(
                  title: 'בחירת איש קשר למקש ' + digit,
                  subtitle: 'לחיצה ארוכה על ' + digit + ' תחייג אליו',
                  options: _contacts.take(40).map((c) {
                    final nm = (c['name'] ?? '').toString();
                    final numRaw = (c['number'] ?? '').toString();
                    return MapEntry<String, String>(
                      normalizePhone(numRaw),
                      nm + ' • ' + numRaw,
                    );
                  }).toList(),
                  currentValue: _speedDial[digit] ?? '',
                  onSelected: (numStr) async {
                    _speedDial[digit] = numStr;
                    await _prefs?.setString('pc_speed_dial', jsonEncode(_speedDial));
                    _toast('מקש ' + digit + ' שויך אל ' + numStr);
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
                icon: Icons.content_copy_rounded,
                label: 'העתק את כל אנשי הקשר',
                onTap: () async {
                  final dump = _contacts
                      .map((c) => (c['name'] ?? '').toString() + ': ' + (c['number'] ?? '').toString())
                      .join('\n');
                  await Clipboard.setData(ClipboardData(text: dump));
                  _toast('הועתקו ' + _contacts.length.toString() + ' אנשי קשר ללוח');
                },
              ),
              _pill(
                icon: Icons.merge_type_rounded,
                label: 'מיזוג כפילויות',
                onTap: _mergeDuplicateContacts,
              ),
              _pill(
                icon: Icons.upload_file_rounded,
                label: 'ייצוא גיבוי VCF',
                onTap: () async {
                  final path = await kCall.invokeMethod<String>('exportVcf') ?? '';
                  _toast(path.isNotEmpty ? 'נשמר: ' + path : 'הייצוא נכשל');
                },
              ),
              _pill(
                icon: Icons.download_rounded,
                label: 'ייבוא גיבוי VCF',
                onTap: () async {
                  final n = await kCall.invokeMethod<int>('importVcf') ?? 0;
                  await _refreshPhoneData();
                  _toast('יובאו ' + n.toString() + ' אנשי קשר');
                },
              ),
            ],
          ),
        ]),
        _settingsCard('קול, שמע ואודות', [
          _settingSelectRow(
            icon: Icons.record_voice_over_rounded,
            title: 'הקראת שם מתקשר',
            subtitle: 'ברירת מחדל: שיחה נכנסת בלבד',
            valueLabel: _ttsModeLabels[_ttsMode] ?? 'שיחה נכנסת בלבד',
            onTap: () => _pickOptionSheet<String>(
              title: 'הקראת שם מתקשר',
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
            title: const Text('השהיה והמשך אוטומטי של נגן מוזיקה', style: TextStyle(fontSize: 13)),
            value: _pauseMusicOnCall,
            onChanged: (v) async {
              setState(() => _pauseMusicOnCall = v);
              await _prefs?.setBool('pc_pause_music', v);
              await _syncNativeRules();
            },
          ),
          Align(
            alignment: Alignment.centerRight,
            child: _pill(
              icon: Icons.info_outline_rounded,
              label: 'אודות • פוֹן קוֹל',
              active: true,
              onTap: () => setState(() => _inAboutSubpage = true),
            ),
          ),
        ]),
      ],
    );
  }

  KeyEventResult _handleGlobalHardwareKey(FocusNode node, KeyEvent ev) {
    if (ev is! KeyDownEvent) return KeyEventResult.ignored;
    final key = ev.logicalKey;
    final label = ev.character ?? '';
    if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowDown || key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.arrowRight || key == LogicalKeyboardKey.tab) {
      _GlowFocusState.showKeyRing.value = true;
      if (key != LogicalKeyboardKey.tab) {
        final dir = key == LogicalKeyboardKey.arrowUp
            ? TraversalDirection.up
            : key == LogicalKeyboardKey.arrowDown
                ? TraversalDirection.down
                : key == LogicalKeyboardKey.arrowLeft
                    ? TraversalDirection.left
                    : TraversalDirection.right;
        FocusScope.of(context).focusInDirection(dir);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    final isCall = key == LogicalKeyboardKey.launchPhone || key.keyLabel.toLowerCase() == 'call';
    final isEnd = key == LogicalKeyboardKey.escape || key == LogicalKeyboardKey.goBack || key.keyLabel.toLowerCase().contains('endcall');
    final isVol = key == LogicalKeyboardKey.audioVolumeUp || key == LogicalKeyboardKey.audioVolumeDown || key == LogicalKeyboardKey.audioVolumeMute;
    if (_callState != 'idle') {
      if (isVol && _callState == 'ringing') {
        kCall.invokeMethod('callAction', {'action': 'silenceRinger'});
        return KeyEventResult.handled;
      }
      if (isEnd) {
        kCall.invokeMethod('callAction', {'action': 'hangup'});
        return KeyEventResult.handled;
      }
      if (_callState == 'ringing' && (isCall || key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter || key == LogicalKeyboardKey.select)) {
        kCall.invokeMethod('callAction', {'action': 'answer'});
        return KeyEventResult.handled;
      }
      if (label.length == 1 && RegExp(r'^[0-9*#]\$').hasMatch(label)) {
        setState(() => _inCallDigits += label);
        kCall.invokeMethod('callAction', {'action': 'dtmf', 'digit': label});
        if (!_inCallPadOpen) {
          _inCallPadOpen = true;
          _openInCallKeypadSheet().whenComplete(() { _inCallPadOpen = false; });
        }
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (isCall) {
      if (_tab == 0 && _focusedLogNum.isNotEmpty) {
        _placeCall(_focusedLogNum, label: _focusedLogName);
      } else {
        _placeCall(_dial);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.backspace && _tab == 1 && _dial.isNotEmpty) {
      setState(() => _dial = _dial.substring(0, _dial.length - 1));
      return KeyEventResult.handled;
    }
    if (label.length == 1 && RegExp(r'^[0-9*#]\$').hasMatch(label)) {
      setState(() { _tab = 1; _dial += label; });
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final isRtl = _lang != 'en';
    if (_callState != 'idle' && !_callMinimized) {
      return Focus(
        autofocus: true,
        onKeyEvent: _handleGlobalHardwareKey,
        child: Directionality(textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr, child: _buildFullScreenCallOverlay()),
      );
    }
    final pages = <Widget>[_buildLogsTab(), _buildDialerTab(), _buildContactsTab(), _buildSettingsTab()];
    final safeTab = _tab.clamp(0, pages.length - 1);
    final navItems = <Map<String, dynamic>>[
      {'icon': Icons.history_rounded, 'label': tr(_lang, 'logs'), 'idx': 0},
      {'icon': Icons.dialpad_rounded, 'label': tr(_lang, 'dialer'), 'idx': 1},
      {'icon': Icons.contacts_rounded, 'label': tr(_lang, 'contacts'), 'idx': 2},
      {'icon': Icons.settings_rounded, 'label': tr(_lang, 'settings'), 'idx': 3},
    ];
    return Focus(
      autofocus: true,
      onKeyEvent: _handleGlobalHardwareKey,
      child: Directionality(
        textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
        child: Scaffold(
          body: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0.0, 0.52, 1.0],
                colors: [Color(0xFF0E3A5D), Color(0xFF071525), Color(0xFF04070D)],
              ),
            ),
            child: SafeArea(child: pages[safeTab]),
          ),
          bottomNavigationBar: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_callState != 'idle') _buildDockedCallPlayerBar(),
                Container(
                  margin: const EdgeInsets.fromLTRB(6, 4, 6, 6),
                  padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
                  decoration: BoxDecoration(color: const Color(0xE00B111E), borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0x28FFFFFF))),
                  child: Row(
                    children: navItems.map((item) {
                      
                      final idx = item['idx'] as int;
                      final active = safeTab == idx;
                      final color = active ? const Color(0xFF38BDF8) : const Color(0xFFCBD5E1);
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
                              color: active ? const Color(0x2838BDF8) : Colors.transparent,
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
                                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: color),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SlideToAnswerBar extends StatefulWidget {
  final VoidCallback onAnswer;
  const _SlideToAnswerBar({required this.onAnswer});
  @override
  State<_SlideToAnswerBar> createState() => _SlideToAnswerBarState();
}

class _SlideToAnswerBarState extends State<_SlideToAnswerBar> {
  double _drag = 0.0;
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 196,
      height: 54,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0x5510B981),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: const Color(0xAA10B981)),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          const Text('החלק למענה', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Colors.white)),
          Positioned(
            right: _drag,
            child: GestureDetector(
              onHorizontalDragUpdate: (d) => setState(() => _drag = (_drag - d.delta.dx).clamp(0.0, 140.0)),
              onHorizontalDragEnd: (_) {
                if (_drag >= 110.0) {
                  widget.onAnswer();
                } else {
                  setState(() => _drag = 0.0);
                }
              },
              child: Container(
                width: 46,
                height: 46,
                decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFF10B981)),
                child: const Icon(Icons.call_rounded, color: Colors.white),
              ),
            ),
          ),
        ],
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
  final Future<void> Function(String number, String group, String sim) onSavedMeta;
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
  String _ringtoneUri = '';
  bool _flashForContact = false;
  int _shakeForContact = 0;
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

  Future<void> _save({bool asDuplicate = false}) async {
    final name = _nameCtrl.text.trim();
    final number = normalizePhone(_numCtrl.text);
    if (name.isEmpty || number.isEmpty) return;
    setState(() => _saving = true);
    await widget.onSavedMeta(number, _group, _sim);
    try {
      await kCall.invokeMethod('upsertContact', {
        'id': asDuplicate ? '' : widget.contactId,
        'name': asDuplicate ? '$name (עותק)' : name,
        'number': number,
        'secondaryNumber': normalizePhone(_secCtrl.text),
        'note': _noteCtrl.text.trim(),
        'photoB64': _photoB64,
        'ringtoneUri': _ringtoneUri,
        'flashOnCall': _flashForContact,
        'shakeCount': _shakeForContact,
      });
    } catch (_) {}
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final photoBytes = tryDecodeB64(_photoB64);
    final previewName = _nameCtrl.text.trim().isEmpty ? 'איש קשר' : _nameCtrl.text.trim();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFF04070D),
        appBar: AppBar(
          backgroundColor: const Color(0xFF081222),
          title: Text(
            widget.contactId.isEmpty ? 'איש קשר חדש' : 'עריכה והתאמה אישית',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
          ),
          actions: [
            TextButton(
              onPressed: _saving ? null : () => _save(),
              child: const Text('שמור', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: Color(0xFF38BDF8))),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            Center(child: ContactAvatar(name: previewName, photoBytes: photoBytes, size: 92)),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TextButton.icon(
                  onPressed: () async {
                    try {
                      final b64 = await kCall.invokeMethod<String>('pickContactPhoto') ?? '';
                      if (b64.isNotEmpty && mounted) setState(() => _photoB64 = b64);
                    } catch (_) {}
                  },
                  icon: const Icon(Icons.photo_library_outlined, size: 18),
                  label: Text(photoBytes == null ? 'הוסף תמונה' : 'החלף תמונה'),
                ),
                if (photoBytes != null)
                  TextButton.icon(
                    onPressed: () => setState(() => _photoB64 = ''),
                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                    label: const Text('הסר תמונה'),
                  ),
              ],
            ),
            TextField(controller: _nameCtrl, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'שם מלא', filled: true, fillColor: Color(0xB80D1321))),
            const SizedBox(height: 10),
            TextField(controller: _numCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'מספר טלפון ראשי', filled: true, fillColor: Color(0xB80D1321))),
            const SizedBox(height: 10),
            TextField(controller: _secCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'מספר נוסף (אופציונלי)', filled: true, fillColor: Color(0xB80D1321))),
            const SizedBox(height: 10),
            TextField(controller: _noteCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'הערה', filled: true, fillColor: Color(0xB80D1321))),
            const SizedBox(height: 12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.music_note_rounded, color: Color(0xFF38BDF8)),
              title: const Text('צלצול אישי לאיש הקשר', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
              subtitle: Text(
                _ringtoneUri.isEmpty ? 'ברירת מחדל של המכשיר' : 'נבחר צלצול אישי',
                style: const TextStyle(fontSize: 11.5, color: Color(0xFF7DD3FC)),
              ),
              trailing: TextButton(
                onPressed: () async {
                  try {
                    final uri = await kCall.invokeMethod<String>('pickContactRingtone') ?? '';
                    if (uri.isNotEmpty && mounted) setState(() => _ringtoneUri = uri);
                  } catch (_) {}
                },
                child: const Text('בחר'),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('הבהוב פנס כשמתקשרים מאיש קשר זה', style: TextStyle(fontSize: 13)),
              value: _flashForContact,
              onChanged: (v) => setState(() => _flashForContact = v),
            ),
            const SizedBox(height: 6),
            const Text('מענה בניעור עבור איש קשר זה', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF38BDF8))),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              children: [0, 2, 3, 4]
                  .map((n) => ChoiceChip(
                        label: Text(n == 0 ? 'לפי הכללי' : '$n ניעורים'),
                        selected: _shakeForContact == n,
                        onSelected: (_) => setState(() => _shakeForContact = n),
                      ))
                  .toList(),
            ),
            const SizedBox(height: 12),
            const Text('תווית', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF38BDF8))),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              children: ['משפחה', 'עבודה', 'כולל']
                  .map((g) => ChoiceChip(label: Text(g), selected: _group == g, onSelected: (_) => setState(() => _group = g)))
                  .toList(),
            ),
            const SizedBox(height: 12),
            const Text('כרטיס סים קבוע לאיש קשר זה', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF38BDF8))),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              children: widget.simLabels.entries
                  .map((e) => ChoiceChip(label: Text(e.value), selected: _sim == e.key, onSelected: (_) => setState(() => _sim = e.key)))
                  .toList(),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: _saving ? null : () => _save(asDuplicate: true),
              icon: const Icon(Icons.copy_all_rounded, color: Color(0xFF38BDF8)),
              label: const Text('שמור עותק חדש של איש הקשר'),
            ),
            if (widget.contactId.isNotEmpty) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () async {
                  await kCall.invokeMethod('deleteContact', {'id': widget.contactId});
                  if (mounted) Navigator.pop(context, true);
                },
                icon: const Icon(Icons.delete_forever_rounded, color: Color(0xFFF87171)),
                label: const Text('מחק איש קשר', style: TextStyle(color: Color(0xFFFCA5A5))),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
