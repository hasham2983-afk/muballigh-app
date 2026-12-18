import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

const String kDefaultSupabaseUrl = 'https://unzdtbvojistsgseyyck.supabase.co';
const String kDefaultSupabaseAnonKey = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InVuemR0YnZvamlzdHNnc2V5eWNrIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTc1NTI0NTEsImV4cCI6MjExMzEyODQ1MX0.Bvp6Ktacj85dp7EX4rbP35jghXxAM2lTD84tnaRnznk';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MuballighApp());
}

class AppColors {
  static const Color primary = Color(0xFF0F4C5C);
  static const Color accent = Color(0xFFE36414);
  static const Color urgent = Color(0xFFC1121F);
  static const Color urgentBg = Color(0xFFFFF0F1);
  static const Color success = Color(0xFF2B9348);
  static const Color bg = Color(0xFFF3F6F8);
  static const Color textDark = Color(0xFF14212B);
  static const Color textMuted = Color(0xFF5C6B73);
}

class UserProfile {
  final String id, name, role, phone;
  UserProfile({required this.id, required this.name, required this.role, this.phone = ''});

  String get roleLabel => role == 'doctor' ? 'دكتور' : role == 'rep' ? 'ممثل الشعبة' : 'طالب';
  bool get canManage => role == 'doctor' || role == 'rep';

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'role': role, 'phone': phone};
  factory UserProfile.fromJson(Map<String, dynamic> j) => UserProfile(
        id: j['id']?.toString() ?? _genId('U'),
        name: j['name']?.toString() ?? 'مستخدم',
        role: j['role']?.toString() ?? 'student',
        phone: j['phone']?.toString() ?? '',
      );
}

class ChannelModel {
  final String code, name, department, adminPin, repPhone, createdBy;
  ChannelModel({
    required this.code,
    required this.name,
    this.department = '',
    required this.adminPin,
    this.repPhone = '',
    this.createdBy = '',
  });

  Map<String, dynamic> toJson() => {
        'code': code,
        'name': name,
        'department': department,
        'admin_pin': adminPin,
        'rep_phone': repPhone,
        'created_by': createdBy,
      };

  factory ChannelModel.fromJson(Map<String, dynamic> j) => ChannelModel(
        code: (j['code'] ?? '').toString().toUpperCase(),
        name: (j['name'] ?? 'كروب مادة').toString(),
        department: (j['department'] ?? '').toString(),
        adminPin: (j['admin_pin'] ?? '0000').toString(),
        repPhone: (j['rep_phone'] ?? '').toString(),
        createdBy: (j['created_by'] ?? '').toString(),
      );
}

class AnnouncementModel {
  final String id, channelCode, senderName, senderRole, body, source, createdAtIso;
  final bool isUrgent;
  final int ackCount;

  AnnouncementModel({
    required this.id,
    required this.channelCode,
    required this.senderName,
    required this.senderRole,
    required this.body,
    this.isUrgent = false,
    this.source = 'online',
    required this.createdAtIso,
    this.ackCount = 0,
  });

  AnnouncementModel copyWith({String? source, int? ackCount}) => AnnouncementModel(
        id: id,
        channelCode: channelCode,
        senderName: senderName,
        senderRole: senderRole,
        body: body,
        isUrgent: isUrgent,
        source: source ?? this.source,
        createdAtIso: createdAtIso,
        ackCount: ackCount ?? this.ackCount,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'channel_code': channelCode,
        'sender_name': senderName,
        'sender_role': senderRole,
        'body': body,
        'is_urgent': isUrgent,
        'source': source,
        'created_at': createdAtIso,
        'ack_count': ackCount,
      };

  factory AnnouncementModel.fromJson(Map<String, dynamic> j) => AnnouncementModel(
        id: (j['id'] ?? _genId('M')).toString(),
        channelCode: (j['channel_code'] ?? '').toString().toUpperCase(),
        senderName: (j['sender_name'] ?? 'الإدارة').toString(),
        senderRole: (j['sender_role'] ?? 'doctor').toString(),
        body: (j['body'] ?? '').toString(),
        isUrgent: j['is_urgent'] == true,
        source: (j['source'] ?? 'online').toString(),
        createdAtIso: (j['created_at'] ?? DateTime.now().toIso8601String()).toString(),
        ackCount: (j['ack_count'] is int)
            ? j['ack_count'] as int
            : int.tryParse((j['ack_count'] ?? '0').toString()) ?? 0,
      );

  String toSmsFormat() => '[مُبلّغ|$channelCode|$id|${isUrgent ? "عاجل" : "عام"}]\n$senderName: $body';
}

String _genId(String p) => '$p${1000 + Random().nextInt(8999)}';

String _genCode() {
  const letters = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
  final r = Random();
  return '${letters[r.nextInt(letters.length)]}${letters[r.nextInt(letters.length)]}-${1000 + r.nextInt(8999)}';
}

String _fmtTime(String iso) {
  try {
    final dt = DateTime.parse(iso).toLocal();
    final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    return '${dt.year}/${dt.month}/${dt.day} - $h:${dt.minute.toString().padLeft(2, '0')} ${dt.hour >= 12 ? "م" : "ص"}';
  } catch (_) {
    return 'الآن';
  }
}

String _roleAr(String role) => role == 'doctor' ? 'دكتور' : role == 'rep' ? 'ممثل الشعبة' : 'طالب';

AnnouncementModel? parseSmsAnnouncement(String rawText) {
  final m = RegExp(r'\[مُبلّغ\|([^\|]+)\|([^\|]+)\|([^\]]+)\]\s*\n?([^:]+):\s*([\s\S]+)').firstMatch(rawText.trim());
  if (m == null) return null;
  return AnnouncementModel(
    id: m.group(2)!.trim(),
    channelCode: m.group(1)!.trim().toUpperCase(),
    senderName: m.group(4)!.trim(),
    senderRole: 'doctor',
    body: m.group(5)!.trim(),
    isUrgent: m.group(3)!.contains('عاجل'),
    source: 'sms',
    createdAtIso: DateTime.now().toIso8601String(),
  );
}

Future<bool> openNativeSms({required String body, String phoneNumber = ''}) async {
  final uri = Uri(
    scheme: 'sms',
    path: phoneNumber.trim(),
    query: 'body=${Uri.encodeComponent(body)}',
  );
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

class AppRepository {
  static const _kProfile = 'muballigh_profile_v1';
  static const _kChannels = 'muballigh_channels_v1';
  static const _kAnnouncements = 'muballigh_announcements_v1';
  static const _kAcked = 'muballigh_acked_ids_v1';
  static const _kUrl = 'muballigh_supa_url_v1';
  static const _kKey = 'muballigh_supa_key_v1';

  late SharedPreferences _prefs;
  UserProfile? profile;
  List<ChannelModel> channels = [];
  List<AnnouncementModel> announcements = [];
  Set<String> ackedIds = {};
  String supabaseUrl = kDefaultSupabaseUrl;
  String supabaseAnonKey = kDefaultSupabaseAnonKey;

  bool get isCloudConfigured =>
      supabaseUrl.startsWith('https://') && !supabaseUrl.contains('YOUR_SUPABASE') && supabaseAnonKey.length > 20;

  Map<String, String> get _headers => {
        'apikey': supabaseAnonKey,
        'Authorization': 'Bearer $supabaseAnonKey',
        'Content-Type': 'application/json',
        'Prefer': 'return=representation',
      };

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    final su = _prefs.getString(_kUrl);
    final sk = _prefs.getString(_kKey);
    if (su != null && su.isNotEmpty) supabaseUrl = su;
    if (sk != null && sk.isNotEmpty) supabaseAnonKey = sk;

    final ps = _prefs.getString(_kProfile);
    if (ps != null) profile = UserProfile.fromJson(jsonDecode(ps) as Map<String, dynamic>);

    final cs = _prefs.getString(_kChannels);
    if (cs != null) {
      channels = (jsonDecode(cs) as List<dynamic>).map((e) => ChannelModel.fromJson(e as Map<String, dynamic>)).toList();
    }

    final asStr = _prefs.getString(_kAnnouncements);
    if (asStr != null) {
      announcements =
          (jsonDecode(asStr) as List<dynamic>).map((e) => AnnouncementModel.fromJson(e as Map<String, dynamic>)).toList();
    }
    ackedIds = (_prefs.getStringList(_kAcked) ?? []).toSet();
  }

  Future<void> saveCloudConfig(String url, String key) async {
    supabaseUrl = url.trim().replaceAll(RegExp(r'/$'), '');
    supabaseAnonKey = key.trim();
    await _prefs.setString(_kUrl, supabaseUrl);
    await _prefs.setString(_kKey, supabaseAnonKey);
  }

  Future<void> saveProfile(UserProfile p) async {
    profile = p;
    await _prefs.setString(_kProfile, jsonEncode(p.toJson()));
  }

  Future<void> _persistLocal() async {
    await _prefs.setString(_kChannels, jsonEncode(channels.map((e) => e.toJson()).toList()));
    await _prefs.setString(_kAnnouncements, jsonEncode(announcements.map((e) => e.toJson()).toList()));
    await _prefs.setStringList(_kAcked, ackedIds.toList());
  }

  Future<bool> createChannel(ChannelModel ch) async {
    channels.removeWhere((c) => c.code == ch.code);
    channels.insert(0, ch);
    await _persistLocal();
    if (!isCloudConfigured) return false;
    try {
      final res = await http
          .post(Uri.parse('$supabaseUrl/rest/v1/channels'), headers: _headers, body: jsonEncode(ch.toJson()))
          .timeout(const Duration(seconds: 10));
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  Future<ChannelModel?> joinChannelByCode(String rawCode, {String? fallbackName}) async {
    final code = rawCode.trim().toUpperCase();
    if (code.isEmpty) return null;
    if (isCloudConfigured) {
      try {
        final res = await http
            .get(Uri.parse('$supabaseUrl/rest/v1/channels?code=eq.${Uri.encodeComponent(code)}&select=*'), headers: _headers)
            .timeout(const Duration(seconds: 10));
        if (res.statusCode == 200) {
          final list = jsonDecode(res.body) as List<dynamic>;
          if (list.isNotEmpty) {
            final ch = ChannelModel.fromJson(list.first as Map<String, dynamic>);
            channels.removeWhere((c) => c.code == ch.code);
            channels.insert(0, ch);
            await _persistLocal();
            await syncChannel(ch.code);
            return ch;
          }
        }
      } catch (_) {}
    }
    final i = channels.indexWhere((c) => c.code == code);
    if (i != -1) return channels[i];
    final local = ChannelModel(
      code: code,
      name: (fallbackName != null && fallbackName.trim().isNotEmpty) ? fallbackName.trim() : 'شعبة ($code)',
      department: 'انضمام أوفلاين / محلي',
      adminPin: '0000',
    );
    channels.insert(0, local);
    await _persistLocal();
    return local;
  }

  Future<void> leaveChannel(String code) async {
    channels.removeWhere((c) => c.code == code);
    announcements.removeWhere((a) => a.channelCode == code);
    await _persistLocal();
  }

  Future<bool> addAnnouncement(AnnouncementModel item, {bool tryUploadOnline = true}) async {
    final i = announcements.indexWhere((a) => a.id == item.id);
    if (i == -1) {
      announcements.insert(0, item);
    } else {
      announcements[i] = item;
    }
    if (!channels.any((c) => c.code == item.channelCode)) {
      channels.insert(0, ChannelModel(code: item.channelCode, name: 'شعبة (${item.channelCode})', department: 'مضافة عبر SMS', adminPin: '0000'));
    }
    await _persistLocal();
    if (!tryUploadOnline || !isCloudConfigured) return false;
    try {
      final res = await http
          .post(
            Uri.parse('$supabaseUrl/rest/v1/announcements'),
            headers: {..._headers, 'Prefer': 'resolution=merge-duplicates'},
            body: jsonEncode({
              'id': item.id,
              'channel_code': item.channelCode,
              'sender_name': item.senderName,
              'sender_role': item.senderRole,
              'body': item.body,
              'is_urgent': item.isUrgent,
              'source': item.source,
              'created_at': item.createdAtIso,
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final si = announcements.indexWhere((a) => a.id == item.id);
        if (si != -1) {
          announcements[si] = announcements[si].copyWith(source: 'online');
          await _persistLocal();
        }
        return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> syncChannel(String code) async {
    if (!isCloudConfigured) return false;
    try {
      final res = await http
          .get(
            Uri.parse('$supabaseUrl/rest/v1/announcements?channel_code=eq.${Uri.encodeComponent(code)}&order=created_at.desc&limit=100'),
            headers: _headers,
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return false;
      final fetched = (jsonDecode(res.body) as List<dynamic>)
          .map((e) => AnnouncementModel.fromJson(e as Map<String, dynamic>))
          .toList();

      final Map<String, int> ackCounts = {};
      try {
        final ar = await http
            .get(Uri.parse('$supabaseUrl/rest/v1/acks?select=announcement_id'), headers: _headers)
            .timeout(const Duration(seconds: 8));
        if (ar.statusCode == 200) {
          for (final row in (jsonDecode(ar.body) as List<dynamic>)) {
            final aid = (row as Map<String, dynamic>)['announcement_id']?.toString();
            if (aid != null) ackCounts[aid] = (ackCounts[aid] ?? 0) + 1;
          }
        }
      } catch (_) {}

      for (final item in fetched) {
        final updated = item.copyWith(ackCount: max(item.ackCount, ackCounts[item.id] ?? 0), source: 'online');
        final idx = announcements.indexWhere((a) => a.id == updated.id);
        if (idx == -1) {
          announcements.add(updated);
        } else {
          announcements[idx] = updated;
        }
      }
      announcements.sort((a, b) => b.createdAtIso.compareTo(a.createdAtIso));
      await _persistLocal();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> acknowledgeAnnouncement(String announcementId) async {
    if (ackedIds.contains(announcementId)) return;
    ackedIds.add(announcementId);
    final idx = announcements.indexWhere((a) => a.id == announcementId);
    if (idx != -1) announcements[idx] = announcements[idx].copyWith(ackCount: announcements[idx].ackCount + 1);
    await _persistLocal();
    if (isCloudConfigured && profile != null) {
      try {
        await http
            .post(
              Uri.parse('$supabaseUrl/rest/v1/acks'),
              headers: {..._headers, 'Prefer': 'resolution=ignore-duplicates'},
              body: jsonEncode({'id': '${announcementId}_${profile!.id}', 'announcement_id': announcementId, 'user_id': profile!.id}),
            )
            .timeout(const Duration(seconds: 8));
      } catch (_) {}
    }
  }

  List<AnnouncementModel> getChannelAnnouncements(String code) {
    final list = announcements.where((a) => a.channelCode == code).toList();
    list.sort((a, b) => b.createdAtIso.compareTo(a.createdAtIso));
    return list;
  }
}

class MuballighApp extends StatefulWidget {
  const MuballighApp({super.key});
  @override
  State<MuballighApp> createState() => _MuballighAppState();
}

class _MuballighAppState extends State<MuballighApp> {
  final AppRepository repo = AppRepository();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    repo.init().then((_) {
      if (mounted) setState(() => _loading = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'مُبلّغ',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: AppColors.primary, primary: AppColors.primary, secondary: AppColors.accent),
        scaffoldBackgroundColor: AppColors.bg,
        appBarTheme: const AppBarTheme(backgroundColor: AppColors.primary, foregroundColor: Colors.white, elevation: 0),
      ),
      builder: (context, child) => Directionality(textDirection: TextDirection.rtl, child: child ?? const SizedBox.shrink()),
      home: _loading
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : repo.profile == null
              ? OnboardingScreen(repo: repo, onFinished: () => setState(() {}))
              : HomeScreen(repo: repo, onProfileChanged: () => setState(() {})),
    );
  }
}

class OnboardingScreen extends StatefulWidget {
  final AppRepository repo;
  final VoidCallback onFinished;
  const OnboardingScreen({super.key, required this.repo, required this.onFinished});
  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  String _role = 'student';

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رجاءً اكتب اسمك أولاً')));
      return;
    }
    await widget.repo.saveProfile(UserProfile(id: _genId('U'), name: name, role: _role, phone: _phoneCtrl.text.trim()));
    widget.onFinished();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 24),
              Center(
                child: Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(24)),
                  child: const Icon(Icons.campaign_rounded, color: Colors.white, size: 46),
                ),
              ),
              const SizedBox(height: 18),
              const Text('أهلاً بك في مُبلّغ', textAlign: TextAlign.center, style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold, color: AppColors.textDark)),
              const SizedBox(height: 8),
              const Text('نظام التبليغات الجامعية الذكي\nيشتغل بالنت، ويحفظ التبليغات أوفلاين، ويدعم رسائل الطوارئ SMS', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: AppColors.textMuted)),
              const SizedBox(height: 28),
              TextField(
                controller: _nameCtrl,
                decoration: InputDecoration(
                  labelText: 'الاسم الكامل (مثلاً: د. علي حسن أو محمد باقر)',
                  prefixIcon: const Icon(Icons.person_outline),
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
              const SizedBox(height: 16),
              const Text('اختر صفتك بالكلية:', style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.textDark)),
              const SizedBox(height: 10),
              Row(
                children: [
                  _roleTile('student', 'طالب', Icons.school_outlined),
                  const SizedBox(width: 8),
                  _roleTile('rep', 'ممثل شعبة', Icons.star_outline_rounded),
                  const SizedBox(width: 8),
                  _roleTile('doctor', 'دكتور', Icons.workspace_premium_outlined),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(
                  labelText: 'رقم الموبايل (اختياري - لجسر الـ SMS)',
                  prefixIcon: const Icon(Icons.phone_outlined),
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
              const SizedBox(height: 26),
              SizedBox(
                height: 54,
                child: ElevatedButton.icon(
                  onPressed: _submit,
                  icon: const Icon(Icons.arrow_forward_rounded),
                  label: const Text('ابدأ الآن', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _roleTile(String value, String label, IconData icon) {
    final selected = _role == value;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _role = value),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
          decoration: BoxDecoration(
            color: selected ? AppColors.primary : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: selected ? AppColors.primary : const Color(0xFFD0DCE2), width: 1.5),
          ),
          child: Column(
            children: [
              Icon(icon, color: selected ? Colors.white : AppColors.primary, size: 26),
              const SizedBox(height: 6),
              Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: selected ? Colors.white : AppColors.textDark)),
            ],
          ),
        ),
      ),
    );
  }
}

class HomeScreen extends StatefulWidget {
  final AppRepository repo;
  final VoidCallback onProfileChanged;
  const HomeScreen({super.key, required this.repo, required this.onProfileChanged});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _syncing = false;

  void _snack(String msg) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  Future<void> _syncAll() async {
    if (!widget.repo.isCloudConfigured) {
      _snack('التطبيق يعمل حالياً بالوضع المحلي + SMS (يمكنك ربط السيرفر من الإعدادات)');
      return;
    }
    setState(() => _syncing = true);
    int ok = 0;
    for (final ch in widget.repo.channels) {
      if (await widget.repo.syncChannel(ch.code)) ok++;
    }
    if (mounted) {
      setState(() => _syncing = false);
      _snack(ok > 0 ? 'تم تحديث $ok قنوات بنجاح' : 'تعذر الاتصال بالإنترنت — عرض النسخة المحفوظة أوفلاين');
    }
  }

  Future<void> _showCreateChannelDialog() async {
    final nameCtrl = TextEditingController();
    final deptCtrl = TextEditingController();
    final repCtrl = TextEditingController(text: widget.repo.profile?.role == 'rep' ? (widget.repo.profile?.phone ?? '') : '');
    final code = _genCode();
    final pin = (1000 + Random().nextInt(8999)).toString();

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إنشاء قناة مادة / شعبة'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'اسم المادة أو الشعبة (مثلاً: برمجة - شعبة B)')),
              const SizedBox(height: 10),
              TextField(controller: deptCtrl, decoration: const InputDecoration(labelText: 'القسم والمرحلة (مثلاً: علوم حاسوب - م1)')),
              const SizedBox(height: 10),
              TextField(controller: repCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'رقم ممثل الشعبة (لجسر الـ SMS الطارئ)')),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(10)),
                child: Column(children: [
                  Text('كود الانضمام للطلاب: $code', style: const TextStyle(fontWeight: FontWeight.bold)),
                  Text('الرمز السري للإدارة: $pin', style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
                ]),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
            onPressed: () async {
              if (nameCtrl.text.trim().isEmpty) return;
              final online = await widget.repo.createChannel(ChannelModel(
                code: code,
                name: nameCtrl.text.trim(),
                department: deptCtrl.text.trim(),
                adminPin: pin,
                repPhone: repCtrl.text.trim(),
                createdBy: widget.repo.profile?.name ?? '',
              ));
              if (ctx.mounted) Navigator.pop(ctx);
              if (mounted) {
                setState(() {});
                _snack(online ? 'تم إنشاء القناة ومزامنتها بالإنترنت! الكود: $code' : 'تم إنشاء القناة محلياً! الكود: $code');
              }
            },
            child: const Text('إنشاء'),
          ),
        ],
      ),
    );
  }

  Future<void> _showJoinChannelDialog() async {
    final codeCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('الانضمام لقناة شعبة'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: codeCtrl, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'أدخل كود القناة (مثلاً: CS-4821)')),
          const SizedBox(height: 10),
          TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'اسم احتياطي (اختياري لو بدون نت)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
            onPressed: () async {
              final ch = await widget.repo.joinChannelByCode(codeCtrl.text, fallbackName: nameCtrl.text);
              if (ctx.mounted) Navigator.pop(ctx);
              if (mounted) {
                setState(() {});
                if (ch != null) _snack('تم الانضمام إلى: ${ch.name}');
              }
            },
            child: const Text('انضمام'),
          ),
        ],
      ),
    );
  }

  Future<void> _showSmsImporterDialog() async {
    final smsCtrl = TextEditingController();
    final clip = await Clipboard.getData('text/plain');
    if (clip?.text != null && clip!.text!.contains('[مُبلّغ|')) smsCtrl.text = clip.text!;
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('📩 استيراد تبليغ من SMS'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('انسخ رسالة الـ SMS التي تبدأ بـ [مُبلّغ|...] والصقها هنا لحفظها داخل قناة المادة فوراً.', style: TextStyle(fontSize: 13, color: AppColors.textMuted)),
            const SizedBox(height: 12),
            TextField(
              controller: smsCtrl,
              maxLines: 5,
              decoration: InputDecoration(
                hintText: '[مُبلّغ|CS-4821|M1234|عاجل]\nد. علي: المحاضرة تأجلت للساعة 10',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
            onPressed: () async {
              final parsed = parseSmsAnnouncement(smsCtrl.text);
              if (parsed == null) {
                _snack('صيغة الرسالة غير صحيحة — تأكد من نسخها بالكامل');
                return;
              }
              final uploaded = await widget.repo.addAnnouncement(parsed, tryUploadOnline: widget.repo.profile?.canManage == true && widget.repo.isCloudConfigured);
              if (ctx.mounted) Navigator.pop(ctx);
              if (mounted) {
                setState(() {});
                _snack(uploaded ? 'تم الاستيراد ورفع التبليغ عبر الجسر لكل الطلاب! 🌐' : 'تم استيراد التبليغ وحفظه في قناة ${parsed.channelCode} ✅');
              }
            },
            child: const Text('استيراد وحفظ'),
          ),
        ],
      ),
    );
  }

  Future<void> _showSettingsDialog() async {
    final urlCtrl = TextEditingController(text: widget.repo.isCloudConfigured ? widget.repo.supabaseUrl : '');
    final keyCtrl = TextEditingController(text: widget.repo.isCloudConfigured ? widget.repo.supabaseAnonKey : '');
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إعدادات الحساب والسيرفر'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('الاسم: ${widget.repo.profile?.name ?? ""}', style: const TextStyle(fontWeight: FontWeight.bold)),
            Text('الصفة: ${widget.repo.profile?.roleLabel ?? ""}'),
            const Divider(height: 24),
            const Text('ربط سيرفر Supabase المجاني (للمزامنة بالإنترنت):', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
            const SizedBox(height: 8),
            TextField(controller: urlCtrl, decoration: const InputDecoration(labelText: 'Supabase Project URL', hintText: 'https://xxxx.supabase.co')),
            const SizedBox(height: 8),
            TextField(controller: keyCtrl, decoration: const InputDecoration(labelText: 'Supabase Anon Key')),
          ]),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await widget.repo.saveProfile(UserProfile(
                id: widget.repo.profile!.id,
                name: widget.repo.profile!.name,
                role: widget.repo.profile!.role == 'student' ? 'doctor' : 'student',
                phone: widget.repo.profile!.phone,
              ));
              if (ctx.mounted) Navigator.pop(ctx);
              widget.onProfileChanged();
              _snack('تم تبديل الصفة إلى: ${widget.repo.profile!.roleLabel}');
            },
            child: const Text('تبديل الصفة'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
            onPressed: () async {
              await widget.repo.saveCloudConfig(urlCtrl.text, keyCtrl.text);
              if (ctx.mounted) Navigator.pop(ctx);
              if (mounted) {
                setState(() {});
                _snack(widget.repo.isCloudConfigured ? 'تم ربط السيرفر السحابي بنجاح 🌐' : 'تم الحفظ (الوضع المحلي + SMS)');
              }
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final profile = widget.repo.profile!;
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('مُبلّغ الكلية', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 19)),
          Text('${profile.name} • ${profile.roleLabel}', style: const TextStyle(fontSize: 12, color: Colors.white70)),
        ]),
        actions: [
          IconButton(tooltip: 'استيراد تبليغ SMS', icon: const Icon(Icons.sms_outlined), onPressed: _showSmsImporterDialog),
          IconButton(
            tooltip: 'تحديث التبليغات',
            icon: _syncing ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.sync_rounded),
            onPressed: _syncing ? null : _syncAll,
          ),
          IconButton(tooltip: 'الإعدادات', icon: const Icon(Icons.settings_outlined), onPressed: _showSettingsDialog),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            color: widget.repo.isCloudConfigured ? const Color(0xFFE6F4EA) : const Color(0xFFFFF4E5),
            child: Row(children: [
              Icon(widget.repo.isCloudConfigured ? Icons.cloud_done_outlined : Icons.offline_bolt_outlined, size: 18, color: widget.repo.isCloudConfigured ? AppColors.success : AppColors.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  widget.repo.isCloudConfigured ? 'الوضع الهجين مفعل: إنترنت + حفظ أوفلاين + طوارئ SMS' : 'وضع أوفلاين + SMS (اربط سيرفر Supabase من الإعدادات للمزامنة)',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textDark),
                ),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _showJoinChannelDialog,
                  icon: const Icon(Icons.group_add_outlined),
                  label: const Text('انضمام بكود'),
                  style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                ),
              ),
              if (profile.canManage) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: _showCreateChannelDialog,
                    icon: const Icon(Icons.add_circle_outline),
                    label: const Text('إنشاء قناة'),
                    style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                  ),
                ),
              ],
            ]),
          ),
          Expanded(
            child: widget.repo.channels.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.forum_outlined, size: 64, color: AppColors.textMuted.withAlpha(120)),
                        const SizedBox(height: 14),
                        const Text('ماكو قنوات مضافة حالياً', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: AppColors.textDark)),
                        const SizedBox(height: 6),
                        Text(
                          profile.canManage ? 'اضغط "إنشاء قناة" لتسوي كروب للمادة أو الشعبة وتشارك الكود ويه الطلاب.' : 'اضغط "انضمام بكود" واكتب الكود اللي ينطيكياه الدكتور أو ممثل الشعبة.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
                        ),
                      ]),
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: _syncAll,
                    child: ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                      itemCount: widget.repo.channels.length,
                      itemBuilder: (context, index) {
                        final ch = widget.repo.channels[index];
                        final msgs = widget.repo.getChannelAnnouncements(ch.code);
                        final lastMsg = msgs.isNotEmpty ? msgs.first : null;
                        return Card(
                          elevation: 1,
                          margin: const EdgeInsets.only(bottom: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                            leading: CircleAvatar(radius: 24, backgroundColor: AppColors.primary, child: Text(ch.name.isNotEmpty ? ch.name[0] : 'م', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18))),
                            title: Row(children: [
                              Expanded(child: Text(ch.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15))),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(8)),
                                child: Text(ch.code, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.primary)),
                              ),
                            ]),
                            subtitle: Padding(
                              padding: const EdgeInsets.only(top: 5),
                              child: Text(
                                lastMsg != null ? '${lastMsg.isUrgent ? "🔴 " : ""}${lastMsg.body}' : (ch.department.isNotEmpty ? ch.department : 'لا توجد تبليغات بعد'),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
                              ),
                            ),
                            onTap: () async {
                              await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ChannelFeedScreen(repo: widget.repo, channel: ch)));
                              if (mounted) setState(() {});
                            },
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class ChannelFeedScreen extends StatefulWidget {
  final AppRepository repo;
  final ChannelModel channel;
  const ChannelFeedScreen({super.key, required this.repo, required this.channel});
  @override
  State<ChannelFeedScreen> createState() => _ChannelFeedScreenState();
}

class _ChannelFeedScreenState extends State<ChannelFeedScreen> {
  bool _syncing = false;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  void _snack(String msg) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  Future<void> _sync() async {
    if (!widget.repo.isCloudConfigured) return;
    setState(() => _syncing = true);
    await widget.repo.syncChannel(widget.channel.code);
    if (mounted) setState(() => _syncing = false);
  }

  Future<void> _copyInvite() async {
    await Clipboard.setData(ClipboardData(text: 'انضم لقناة "${widget.channel.name}" في تطبيق مُبلّغ عبر الكود: ${widget.channel.code}'));
    _snack('تم نسخ دعوة الانضمام والكود: ${widget.channel.code}');
  }

  Future<void> _openComposer() async {
    final bodyCtrl = TextEditingController();
    final phoneCtrl = TextEditingController(text: widget.channel.repPhone);
    bool isUrgent = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('نشر تبليغ جديد', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                TextField(
                  controller: bodyCtrl,
                  maxLines: 4,
                  decoration: InputDecoration(
                    hintText: 'اكتب نص التبليغ هنا (موعد امتحان، تأجيل محاضرة...)',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 10),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('تبليغ عاجل / طارئ 🔴', style: TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: const Text('يظهر بتمييز أحمر بارز لكل الطلاب'),
                  value: isUrgent,
                  onChanged: (v) => setModalState(() => isUrgent = v),
                ),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'رقم المستلم عند إرسال SMS (مثلاً رقم الممثل - اختياري)', prefixIcon: Icon(Icons.phone_android)),
                ),
                const SizedBox(height: 16),
                Row(children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 13)),
                      icon: const Icon(Icons.cloud_upload_outlined),
                      label: const Text('نشر بالنت 🌐'),
                      onPressed: () async {
                        final text = bodyCtrl.text.trim();
                        if (text.isEmpty) return;
                        final msg = AnnouncementModel(
                          id: _genId('M'),
                          channelCode: widget.channel.code,
                          senderName: widget.repo.profile!.name,
                          senderRole: widget.repo.profile!.role,
                          body: text,
                          isUrgent: isUrgent,
                          source: 'local',
                          createdAtIso: DateTime.now().toIso8601String(),
                        );
                        final online = await widget.repo.addAnnouncement(msg, tryUploadOnline: true);
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) {
                          setState(() {});
                          _snack(online ? 'تم نشر التبليغ للجميع بالإنترنت 🌐' : 'لا يوجد إنترنت — تم حفظه محلياً ويمكنك إرساله SMS');
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(backgroundColor: AppColors.accent, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 13)),
                      icon: const Icon(Icons.sms_rounded),
                      label: const Text('بدون نت (SMS)'),
                      onPressed: () async {
                        final text = bodyCtrl.text.trim();
                        if (text.isEmpty) return;
                        final msg = AnnouncementModel(
                          id: _genId('M'),
                          channelCode: widget.channel.code,
                          senderName: widget.repo.profile!.name,
                          senderRole: widget.repo.profile!.role,
                          body: text,
                          isUrgent: isUrgent,
                          source: 'sms',
                          createdAtIso: DateTime.now().toIso8601String(),
                        );
                        await widget.repo.addAnnouncement(msg, tryUploadOnline: false);
                        final opened = await openNativeSms(body: msg.toSmsFormat(), phoneNumber: phoneCtrl.text);
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) {
                          setState(() {});
                          if (!opened) {
                            await Clipboard.setData(ClipboardData(text: msg.toSmsFormat()));
                            _snack('تم نسخ نص رسالة الـ SMS للحافظة لإرسالها يدوياً');
                          }
                        }
                      },
                    ),
                  ),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.repo.getChannelAnnouncements(widget.channel.code);
    final canPost = widget.repo.profile?.canManage == true;

    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.channel.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
          Text('كود القناة: ${widget.channel.code}', style: const TextStyle(fontSize: 12, color: Colors.white70)),
        ]),
        actions: [
          IconButton(tooltip: 'نسخ كود الدعوة', icon: const Icon(Icons.share_outlined), onPressed: _copyInvite),
          IconButton(
            tooltip: 'مزامنة',
            icon: _syncing ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.refresh_rounded),
            onPressed: _syncing ? null : _sync,
          ),
          PopupMenuButton<String>(
            onSelected: (val) async {
              if (val == 'leave') {
                await widget.repo.leaveChannel(widget.channel.code);
                if (context.mounted) Navigator.pop(context);
              }
            },
            itemBuilder: (_) => const [PopupMenuItem(value: 'leave', child: Text('مغادرة القناة'))],
          ),
        ],
      ),
      floatingActionButton: canPost
          ? FloatingActionButton.extended(onPressed: _openComposer, backgroundColor: AppColors.primary, foregroundColor: Colors.white, icon: const Icon(Icons.campaign_rounded), label: const Text('تبليغ جديد'))
          : null,
      body: items.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(28),
                child: Text('لا توجد تبليغات في هذه القناة حالياً.\nعند وصول أي تبليغ سيُحفظ تلقائياً لتصفحه بدون إنترنت.', textAlign: TextAlign.center, style: TextStyle(color: AppColors.textMuted, fontSize: 14)),
              ),
            )
          : RefreshIndicator(
              onRefresh: _sync,
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 90),
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final item = items[index];
                  final acked = widget.repo.ackedIds.contains(item.id);
                  return Card(
                    elevation: item.isUrgent ? 3 : 1,
                    margin: const EdgeInsets.only(bottom: 12),
                    color: item.isUrgent ? AppColors.urgentBg : Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(color: item.isUrgent ? AppColors.urgent : const Color(0xFFE0E7EC), width: item.isUrgent ? 1.5 : 1),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Expanded(child: Text('${item.senderName} (${_roleAr(item.senderRole)})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.textDark))),
                          if (item.isUrgent)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(color: AppColors.urgent, borderRadius: BorderRadius.circular(8)),
                              child: const Text('عاجل', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                            ),
                        ]),
                        const SizedBox(height: 4),
                        Text(
                          '${_fmtTime(item.createdAtIso)}  •  ${item.source == "sms" ? "📩 عبر SMS" : item.source == "online" ? "🌐 إنترنت" : "💾 محلي"}  •  #${item.id}',
                          style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                        ),
                        const Divider(height: 18),
                        SelectableText(item.body, style: const TextStyle(fontSize: 15, height: 1.5, color: AppColors.textDark)),
                        const SizedBox(height: 12),
                        Wrap(spacing: 8, runSpacing: 6, children: [
                          ActionChip(
                            avatar: Icon(acked ? Icons.check_circle : Icons.check_circle_outline, size: 18, color: acked ? AppColors.success : AppColors.primary),
                            label: Text(acked ? 'تم الاستلام (${item.ackCount})' : 'تم الاستلام ✅ (${item.ackCount})', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: acked ? AppColors.success : AppColors.primary)),
                            onPressed: () async {
                              await widget.repo.acknowledgeAnnouncement(item.id);
                              if (mounted) setState(() {});
                            },
                          ),
                          ActionChip(
                            avatar: const Icon(Icons.sms_outlined, size: 17),
                            label: const Text('تحويل SMS', style: TextStyle(fontSize: 12)),
                            onPressed: () async => await openNativeSms(body: item.toSmsFormat()),
                          ),
                          if (canPost && item.source != 'online' && widget.repo.isCloudConfigured)
                            ActionChip(
                              avatar: const Icon(Icons.cloud_upload_outlined, size: 17, color: AppColors.primary),
                              label: const Text('رفع للنت 🌐', style: TextStyle(fontSize: 12)),
                              onPressed: () async {
                                final ok = await widget.repo.addAnnouncement(item, tryUploadOnline: true);
                                if (mounted) {
                                  setState(() {});
                                  _snack(ok ? 'تم رفع التبليغ لكل الطلاب عبر النت 🌐' : 'تعذر الرفع — تأكد من الإنترنت');
                                }
                              },
                            ),
                        ]),
                      ]),
                    ),
                  );
                },
              ),
            ),
    );
  }
}
