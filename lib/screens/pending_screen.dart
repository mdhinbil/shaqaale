import 'package:flutter/material.dart';
import '../main.dart';
import '../data/cloud.dart';

/// Shown instead of the HR app once a company's 30-day free trial is over
/// and MareegTech has not switched its plan on yet.
class PendingScreen extends StatefulWidget {
  const PendingScreen({super.key});
  @override
  State<PendingScreen> createState() => _PendingScreenState();
}

class _PendingScreenState extends State<PendingScreen> {
  bool _busy = false;

  void _say(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _check() async {
    setState(() => _busy = true);
    try {
      await cloud.refreshWorkspace();
      if (mounted && !cloud.wsApproved) {
        _say(t('Not switched on yet — we do it as soon as your payment arrives',
            'Weli lama furin — waan furaynaa marka lacagtaadu timaado'));
      }
    } catch (e) {
      _say(Cloud.errText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _switch() async {
    store.signOut();
    await cloud.signOut();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [kNavy, Color(0xFF1A4DC4)],
          ),
        ),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(26),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 66,
                        height: 66,
                        decoration: BoxDecoration(
                            color: const Color(0xFFFFF4E5),
                            borderRadius: BorderRadius.circular(16)),
                        child: const Icon(Icons.lock_clock,
                            color: Color(0xFFE0842B), size: 34),
                      ),
                      const SizedBox(height: 16),
                      Text(t('Your free trial has ended', 'Tijaabadaadii bilaashka ahayd way dhammaatay'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.w800,
                              color: kNavy)),
                      const SizedBox(height: 8),
                      Text(
                        t(
                            '${cloud.wsName.isNotEmpty ? '“${cloud.wsName}”' : 'Your company'} '
                                'has used Shaqaale free for 30 days. Choose a plan '
                                '(MS50, MS100, MS200 or MS500) to keep going — your '
                                'records are safe and come back as soon as it is on.',
                            '${cloud.wsName.isNotEmpty ? '“${cloud.wsName}”' : 'Shirkaddaadu'} '
                                'waxay Shaqaale bilaash u isticmaashay 30 maalmood. '
                                'Dooro qorshe (MS50, MS100, MS200 ama MS500) si aad u '
                                'sii wadato — diiwaannadaadu way badbaadsan yihiin, '
                                'waxayna soo laabanayaan marka la furo.'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontSize: 13.5, color: Color(0xFF5C6B82), height: 1.4),
                      ),
                      const SizedBox(height: 12),
                      const SelectableText('mareegtech.com/members',
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF1A4DC4))),
                      const SizedBox(height: 12),
                      Text(cloud.email,
                          style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF6B7688))),
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: _busy ? null : _check,
                          icon: _busy
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: Colors.white))
                              : const Icon(Icons.refresh),
                          label: Text(t('Check again', 'Dib u hubi')),
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: _busy ? null : _switch,
                        child: Text(t('Sign out', 'Ka bax')),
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
