// «جلسة برمجة»: consent once + owner activation bound to this device.
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'models/platform_model.dart';
import 'common.dart';

const _api = 'http://83.141.66.94:21120';

class JalsaGate extends StatefulWidget {
  final Widget child;
  const JalsaGate({super.key, required this.child});
  @override
  State<JalsaGate> createState() => _JalsaGateState();
}

class _JalsaGateState extends State<JalsaGate> {
  String _state = 'loading'; // loading | consent | code | ok | blocked
  String _uuid = '', _id = '', _msg = '';
  final _code = TextEditingController();

  @override
  void initState() {
    super.initState();
    _start();
  }

  String _get(String k) => bind.mainGetLocalOption(key: k);

  Future<Map<String, dynamic>?> _post(String path, Map body) async {
    try {
      final r = await http
          .post(Uri.parse('$_api$path'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode(body))
          .timeout(const Duration(seconds: 12));
      return jsonDecode(r.body) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  Future<void> _apply(Map<String, dynamic> r) async {
    final pw = (r['pw'] ?? '') as String;
    if (pw.isNotEmpty) {
      await bind.mainSetPermanentPasswordWithResult(password: pw);
      await bind.mainSetOption(
          key: 'verification-method', value: 'use-permanent-password');
      await bind.mainSetOption(key: 'approve-mode', value: 'password');
    }
    // faster over weak Sudanese links: low quality + light codec, no scam popup
    await bind.mainSetUserDefaultOption(key: 'image_quality', value: 'low');
    await bind.mainSetUserDefaultOption(key: 'codec-preference', value: 'vp8');
    await bind.mainSetUserDefaultOption(key: 'custom-fps', value: '20');
    bind.mainSetLocalOption(key: 'show-scam-warning', value: 'N');
    bind.mainSetLocalOption(key: 'disable-floating-window', value: 'Y');
    await bind.mainSetOption(key: 'enable-audio', value: 'N');
    bind.mainSetLocalOption(key: 'jalsa-ok', value: _uuid);
    bind.mainSetLocalOption(
        key: 'jalsa-role', value: (r['role'] ?? 'client') as String);
    _watchSessions();
    setState(() => _state = 'ok');
  }

  // report each incoming control session (start/end) to the owner's log
  final Set<String> _live = {};
  bool _watching = false;
  void _watchSessions() {
    if (_watching) return;
    _watching = true;
    final sm = gFFI.serverModel;
    sm.addListener(() {
      final now = sm.clients
          .where((c) => !c.disconnected)
          .map((c) => c.peerId)
          .toSet();
      for (final p in now.difference(_live)) {
        _post('/log', {'uuid': _uuid, 'id': _id, 'event': 'start', 'peer': p});
      }
      for (final p in _live.difference(now)) {
        _post('/log', {'uuid': _uuid, 'id': _id, 'event': 'end', 'peer': p});
      }
      _live
        ..clear()
        ..addAll(now);
    });
  }

  Future<void> _start() async {
    _uuid = await bind.mainGetUuid();
    _id = await bind.mainGetMyId();
    if (_get('jalsa-consent') != 'Y') {
      setState(() => _state = 'consent');
      return;
    }
    final r = await _post('/check', {'uuid': _uuid, 'id': _id});
    if (r == null) {
      // offline: allow only if this same device was approved before
      setState(() => _state = _get('jalsa-ok') == _uuid ? 'ok' : 'code');
      if (_state == 'code') _msg = 'تعذر الاتصال بالخادم، حاول لاحقاً';
      return;
    }
    if (r['status'] == 'ok') return _apply(r);
    bind.mainSetLocalOption(key: 'jalsa-ok', value: '');
    setState(() => _state = r['status'] == 'blocked' ? 'blocked' : 'code');
  }

  Future<void> _activate() async {
    final r = await _post('/activate',
        {'uuid': _uuid, 'id': _id, 'code': _code.text.trim()});
    if (r != null && r['status'] == 'ok') return _apply(r);
    setState(() => _msg = r == null ? 'تعذر الاتصال بالخادم' : 'الكود غير صحيح');
  }

  Widget _page(List<Widget> c) => MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
              appBar: AppBar(title: const Text('جلسة برمجة')),
              body: SafeArea(
                  child: ListView(
                      padding: const EdgeInsets.all(20), children: c)))));

  @override
  Widget build(BuildContext context) {
    switch (_state) {
      case 'ok':
        return widget.child;
      case 'loading':
        return _page([const Center(child: CircularProgressIndicator())]);
      case 'consent':
        return _page([
          const Text('موافقة على التحكم عن بعد',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          const Text(
              'بالموافقة تسمح لمالك التطبيق فقط بمشاهدة شاشة هذا الجهاز والتحكم فيه ونقل الملفات، '
              'لغرض الدعم الفني والبرمجة. أثناء أي جلسة يظهر إشعار دائم على شاشتك، '
              'وتستطيع إيقاف الجلسة في أي لحظة من الإشعار أو من داخل التطبيق.'),
          const SizedBox(height: 20),
          ElevatedButton(
              onPressed: () {
                bind.mainSetLocalOption(key: 'jalsa-consent', value: 'Y');
                _start();
              },
              child: const Text('أوافق')),
        ]);
      case 'blocked':
        return _page([
          const Text('هذا الجهاز موقوف من المالك.',
              style: TextStyle(fontSize: 18)),
        ]);
      default:
        return _page([
          const Text('تفعيل هذا الجهاز',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Text('أرسل للمالك رقم جهازك: $_id'),
          const SizedBox(height: 12),
          TextField(
              controller: _code,
              keyboardType: TextInputType.number,
              decoration:
                  const InputDecoration(labelText: 'كود التفعيل من المالك')),
          const SizedBox(height: 12),
          ElevatedButton(onPressed: _activate, child: const Text('تفعيل')),
          if (_msg.isNotEmpty)
            Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_msg, style: const TextStyle(color: Colors.red))),
          TextButton(onPressed: _start, child: const Text('إعادة الفحص')),
        ]);
    }
  }
}
