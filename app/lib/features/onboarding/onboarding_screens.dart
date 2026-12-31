import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../data/providers.dart';

/// Set once the splash has been on screen long enough (or the learner taps Let's go).
final splashDone = ValueNotifier<bool>(false);

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _road =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 3200), () => splashDone.value = true);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _road.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: K53Colors.asphalt,
        body: Stack(children: [
          // The road: a dashed yellow centre line moving towards the learner.
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _road,
              builder: (_, __) => CustomPaint(painter: _RoadPainter(_road.value)),
            ),
          ),
          SafeArea(
            child: Column(children: [
              const Spacer(flex: 3),
              const GuruPortrait(size: 190),
              const SizedBox(height: 14),
              Text('K53 GURU', style: K53Style.display(72, color: K53Colors.white)),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(color: K53Colors.yellow, borderRadius: BorderRadius.circular(6)),
                child: const Text('LEARN · PRACTISE · PASS',
                    style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 2.5, color: K53Colors.ink)),
              ),
              const SizedBox(height: 10),
              const Text('Your K53 learner and driver\'s licence coach',
                  style: TextStyle(color: K53Colors.white, fontWeight: FontWeight.w700)),
              const Spacer(flex: 4),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                child: K53Button(
                  label: "Let's go",
                  background: K53Colors.yellow,
                  foreground: K53Colors.ink,
                  shadow: K53Colors.ink,
                  onPressed: () => splashDone.value = true,
                ),
              ),
            ]),
          ),
        ]),
      );
}

class _RoadPainter extends CustomPainter {
  _RoadPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width / 2;
    final dash = Paint()
      ..color = K53Colors.yellow
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;
    const len = 34.0, gap = 30.0;
    for (var y = -len - gap + t * (len + gap); y < size.height; y += len + gap) {
      canvas.drawLine(Offset(x, y), Offset(x, y + len), dash);
    }
    final edge = Paint()
      ..color = Colors.white24
      ..strokeWidth = 3;
    canvas.drawLine(Offset(size.width * 0.12, 0), Offset(size.width * 0.12, size.height), edge);
    canvas.drawLine(Offset(size.width * 0.88, 0), Offset(size.width * 0.88, size.height), edge);
  }

  @override
  bool shouldRepaint(_RoadPainter old) => old.t != t;
}

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: K53Colors.yellow,
      body: SafeArea(
        child: Column(
          children: [
            const Spacer(),
            const GuruPortrait(size: 170),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: K53Card(
                child: const Text(
                  "Sawubona! I'm the K53 Guru. Let's get you that licence.",
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
            const Spacer(),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
              decoration: const BoxDecoration(
                color: K53Colors.paper,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
                border: Border(top: BorderSide(color: K53Colors.ink, width: 3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('PASS YOUR K53 FIRST TIME', style: K53Style.display(40)),
                  const SizedBox(height: 10),
                  const _Point(Icons.play_circle, 'Video lessons for every part of the K53 manual'),
                  const _Point(Icons.quiz, 'Mock tests just like the computerised DLTC test'),
                  const _Point(Icons.verified, 'Driving schools near you, checked by the K53 Guru'),
                  const SizedBox(height: 18),
                  K53Button(label: 'Get started', onPressed: () => context.push('/auth')),
                  const SizedBox(height: 10),
                  Center(
                    child: TextButton(
                      onPressed: () => context.push('/auth?mode=login'),
                      child: const Text('I already have an account',
                          style: TextStyle(fontWeight: FontWeight.w800, color: K53Colors.ink)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Point extends StatelessWidget {
  const _Point(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(children: [
          Icon(icon, color: K53Colors.ink),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
        ]),
      );
}

class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key, required this.signUp});
  final bool signUp;

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  late bool _signUp = widget.signUp;
  bool _busy = false;
  bool _hide = true;

  @override
  void dispose() {
    for (final c in [_name, _email, _phone, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final repo = ref.read(repoProvider);
    try {
      if (_signUp) {
        await repo.signUp(
          name: _name.text.trim(),
          email: _email.text.trim(),
          password: _password.text,
          phone: _phone.text.trim().isEmpty ? null : _phone.text.trim(),
        );
        if (mounted) context.go('/goal');
      } else {
        await repo.signIn(_email.text.trim(), _password.text);
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) showSnack(context, _message(e.code));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _social(Future<bool?> Function() signIn) async {
    setState(() => _busy = true);
    try {
      final isNew = await signIn();
      if (isNew == true && mounted) context.go('/goal');
    } on FirebaseAuthException catch (e) {
      if (mounted) showSnack(context, _message(e.code));
    } catch (e) {
      if (mounted) showSnack(context, 'Sign-in did not work. Please try again.');
      debugPrint('Social sign-in: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _message(String code) => switch (code) {
        'email-already-in-use' => 'That email already has an account. Log in instead.',
        'invalid-email' => 'Check your email address.',
        'weak-password' => 'Use at least 8 characters for your password.',
        'invalid-credential' || 'wrong-password' || 'user-not-found' => 'Email or password is wrong.',
        'network-request-failed' => 'No internet. Check your connection.',
        _ => 'Something went wrong ($code).',
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: K53TopBar(title: _signUp ? 'Create account' : 'Log in'),
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(18),
            children: [
              if (_signUp) ...[
                TextFormField(
                  controller: _name,
                  decoration: const InputDecoration(labelText: 'Your name'),
                  textCapitalization: TextCapitalization.words,
                  autofillHints: const [AutofillHints.name],
                  validator: (v) => (v ?? '').trim().isEmpty ? 'Enter your name' : null,
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _phone,
                  decoration: const InputDecoration(
                      labelText: 'Cellphone (optional)', helperText: 'Driving schools use it to call you back'),
                  keyboardType: TextInputType.phone,
                  autofillHints: const [AutofillHints.telephoneNumber],
                ),
                const SizedBox(height: 14),
              ],
              TextFormField(
                controller: _email,
                decoration: const InputDecoration(labelText: 'Email'),
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                validator: (v) => (v ?? '').contains('@') ? null : 'Enter a valid email',
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _password,
                obscureText: _hide,
                decoration: InputDecoration(
                  labelText: 'Password',
                  suffixIcon: IconButton(
                    tooltip: _hide ? 'Show password' : 'Hide password',
                    icon: Icon(_hide ? Icons.visibility : Icons.visibility_off),
                    onPressed: () => setState(() => _hide = !_hide),
                  ),
                ),
                autofillHints: [_signUp ? AutofillHints.newPassword : AutofillHints.password],
                validator: (v) => (v ?? '').length < 8 ? 'At least 8 characters' : null,
              ),
              if (!_signUp)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () async {
                      if (!_email.text.contains('@')) {
                        showSnack(context, 'Type your email first.');
                        return;
                      }
                      await ref.read(repoProvider).resetPassword(_email.text.trim());
                      if (context.mounted) showSnack(context, 'Password reset email sent.');
                    },
                    child: const Text('Forgot password?',
                        style: TextStyle(color: K53Colors.ink, fontWeight: FontWeight.w700)),
                  ),
                ),
              const SizedBox(height: 22),
              K53Button(
                label: _signUp ? 'Create account' : 'Log in',
                busy: _busy,
                onPressed: _submit,
              ),
              const SizedBox(height: 16),
              const Row(children: [
                Expanded(child: Divider()),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10),
                  child: Text('or', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
                Expanded(child: Divider()),
              ]),
              const SizedBox(height: 12),
              _SocialButton(
                label: 'Continue with Google',
                icon: SvgPicture.asset('assets/brand/google-g.svg', width: 22, height: 22),
                onPressed: _busy ? null : () => _social(ref.read(repoProvider).signInWithGoogle),
              ),
              if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) ...[
                const SizedBox(height: 10),
                _SocialButton(
                  label: 'Continue with Apple',
                  icon: const Icon(Icons.apple, size: 26, color: Colors.white),
                  dark: true,
                  onPressed: _busy ? null : () => _social(ref.read(repoProvider).signInWithApple),
                ),
              ],
              const SizedBox(height: 12),
              Center(
                child: TextButton(
                  onPressed: () => setState(() => _signUp = !_signUp),
                  child: Text(_signUp ? 'I already have an account' : 'New here? Create an account',
                      style: const TextStyle(fontWeight: FontWeight.w800, color: K53Colors.ink)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SocialButton extends StatelessWidget {
  const _SocialButton({required this.label, required this.icon, required this.onPressed, this.dark = false});
  final String label;
  final Widget icon;
  final VoidCallback? onPressed;
  final bool dark;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 52,
        child: OutlinedButton(
          style: OutlinedButton.styleFrom(
            backgroundColor: dark ? Colors.black : Colors.white,
            foregroundColor: dark ? Colors.white : K53Colors.ink,
            side: const BorderSide(color: K53Colors.ink, width: 2),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          onPressed: onPressed,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            icon,
            const SizedBox(width: 10),
            Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          ]),
        ),
      );
}

/// Pick a licence code and a target test date.
class GoalScreen extends ConsumerStatefulWidget {
  const GoalScreen({super.key});

  @override
  ConsumerState<GoalScreen> createState() => _GoalScreenState();
}

class _GoalScreenState extends ConsumerState<GoalScreen> {
  String _code = '2';
  DateTime? _date;
  bool _busy = false;

  static const _codes = [
    ('1', 'Code 1', 'Motorcycle'),
    ('2', 'Code 2', 'Light vehicle (car, bakkie)'),
    ('3', 'Code 3', 'Heavy vehicle (truck, bus)'),
  ];

  Future<void> _save() async {
    final uid = ref.read(authProvider).valueOrNull;
    if (uid == null) return;
    setState(() => _busy = true);
    await ref.read(repoProvider).updateUser(uid, {
      'licenceCode': _code,
      'goalDate': _date == null ? null : Timestamp.fromDate(_date!),
    });
    if (mounted) context.go('/home');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const K53TopBar(title: 'Set your goal', subtitle: 'You can change this later'),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          const Text("Which learner's licence are you writing?",
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          for (final c in _codes) ...[
            K53Card(
              color: _code == c.$1 ? K53Colors.yellow : K53Colors.white,
              semanticLabel: '${c.$2}, ${c.$3}${_code == c.$1 ? ', selected' : ''}',
              onTap: () => setState(() => _code = c.$1),
              child: Row(children: [
                Text(c.$2.toUpperCase(), style: K53Style.display(28)),
                const SizedBox(width: 12),
                Expanded(child: Text(c.$3, style: const TextStyle(fontWeight: FontWeight.w700))),
                if (_code == c.$1) const Icon(Icons.check_circle, color: K53Colors.ink),
              ]),
            ),
            const SizedBox(height: 12),
          ],
          const SizedBox(height: 8),
          const Text('When is your test?', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          K53Card(
            semanticLabel: 'Choose test date',
            onTap: () async {
              final now = DateTime.now();
              final d = await showDatePicker(
                context: context,
                firstDate: now,
                lastDate: now.add(const Duration(days: 365)),
                initialDate: _date ?? now.add(const Duration(days: 30)),
              );
              if (d != null) setState(() => _date = d);
            },
            child: Row(children: [
              const Icon(Icons.event),
              const SizedBox(width: 10),
              Text(
                _date == null
                    ? 'Not booked yet'
                    : '${_date!.day}/${_date!.month}/${_date!.year}',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
            ]),
          ),
          const SizedBox(height: 28),
          K53Button(label: "Let's go", busy: _busy, onPressed: _save),
        ],
      ),
    );
  }
}
