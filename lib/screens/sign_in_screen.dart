import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:dentpass/data/models.dart';
import 'package:dentpass/data/repo.dart';
import 'package:dentpass/l10n/app_localizations.dart';
import 'package:dentpass/screens/info_screens.dart';
import 'package:dentpass/screens/password_screens.dart';
import 'package:dentpass/screens/profile_screen.dart';
import 'package:dentpass/services/shared_link.dart';
import 'package:dentpass/theme.dart';
import 'package:dentpass/ui/kinds.dart';
import 'package:dentpass/ui/widgets.dart';

/// Signed out: a short welcome first, then the email (or Google) sign-in.
/// Someone opening a shared slot goes straight to the form, with the slot on top.
class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, this.showWelcome = true});

  /// False opens straight on the form (tests, and links that want the form).
  final bool showWelcome;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  late bool _welcome = widget.showWelcome && SharedLink.slotId == null;
  // Someone opening a shared slot is most likely new
  bool _signUp = SharedLink.slotId != null;
  bool _agreed = false;
  bool _triedSignUp = false;
  bool _busy = false;
  bool _hidePassword = true;
  String? _notice;
  late final Future<bool> _google = repo.googleEnabled();

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _openForm({required bool signUp}) => setState(() {
        _welcome = false;
        _signUp = signUp;
        _notice = null;
      });

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    if (_signUp && !_agreed) {
      setState(() => _triedSignUp = true);
      return;
    }
    setState(() {
      _busy = true;
      _notice = null;
    });
    final t = AppLocalizations.of(context);
    try {
      if (_signUp) {
        final res = await repo.signUp(_email.text.trim(), _password.text);
        // With email confirmation on, there is no session until the link is opened.
        if (res.session == null && mounted) {
          setState(() {
            _notice = t.checkEmail;
            _signUp = false;
          });
        }
      } else {
        await repo.signIn(_email.text.trim(), _password.text);
      }
    } catch (e) {
      if (mounted) setState(() => _notice = errorText(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _withGoogle() async {
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      await repo.signInWithGoogle();
    } catch (e) {
      if (mounted) setState(() => _notice = errorText(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 450),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, a) => FadeTransition(
        opacity: a,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, 0.04), end: Offset.zero).animate(a),
          child: child,
        ),
      ),
      child: _welcome
          ? _Welcome(
              key: const ValueKey('welcome'),
              onStart: () => _openForm(signUp: true),
              onSignIn: () => _openForm(signUp: false),
            )
          : KeyedSubtree(key: const ValueKey('form'), child: _formPage(context)),
    );
  }

  Widget _formPage(BuildContext context) {
    final t = AppLocalizations.of(context);
    final shared = SharedLink.slotId != null;
    return Scaffold(
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
            children: [
              Row(children: [
                if (!shared)
                  RoundButton(
                    icon: Icons.arrow_back_rounded, // turns to face right in Arabic by itself
                    tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                    onTap: () => setState(() => _welcome = true),
                  )
                else
                  const _Logo(),
                const Spacer(),
                const LanguageSwitchButton(),
              ]),
              const SizedBox(height: 22),
              if (shared) ...[
                _SharedSlotPreview(slotId: SharedLink.slotId!),
                const SizedBox(height: 26),
              ],
              Text(_signUp ? t.signUpTitle : t.signInTitle,
                  style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800, height: 1.25, letterSpacing: -0.4)),
              const SizedBox(height: 8),
              Text(_signUp ? t.signUpLead : t.signInLead,
                  style: const TextStyle(fontSize: 15.5, height: 1.55, color: AppColors.body)),
              const SizedBox(height: 24),
              // Shown only once Google sign-in is switched on in Supabase
              FutureBuilder<bool>(
                future: _google,
                builder: (context, snap) {
                  if (snap.data != true) return const SizedBox.shrink();
                  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    _GoogleButton(label: t.continueWithGoogle, onTap: _busy ? null : _withGoogle),
                    if (_signUp) ...[
                      const SizedBox(height: 8),
                      Text(t.googleAgree,
                          textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5, color: AppColors.muted, height: 1.4)),
                    ],
                    const SizedBox(height: 18),
                    Row(children: [
                      const Expanded(child: Divider(color: AppColors.line)),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Text(t.orWithEmail, style: const TextStyle(color: AppColors.muted, fontWeight: FontWeight.w600)),
                      ),
                      const Expanded(child: Divider(color: AppColors.line)),
                    ]),
                    const SizedBox(height: 18),
                  ]);
                },
              ),
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(labelText: t.email, prefixIcon: const Icon(Icons.alternate_email_rounded)),
                validator: (v) => (v == null || !v.contains('@') || !v.contains('.')) ? t.emailInvalid : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _password,
                obscureText: _hidePassword,
                autofillHints: [_signUp ? AutofillHints.newPassword : AutofillHints.password],
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(
                  labelText: t.password,
                  helperText: _signUp ? t.passwordTooShort : null,
                  prefixIcon: const Icon(Icons.lock_outline_rounded),
                  suffixIcon: IconButton(
                    tooltip: _hidePassword ? t.showPassword : t.hidePassword,
                    onPressed: () => setState(() => _hidePassword = !_hidePassword),
                    icon: Icon(_hidePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                  ),
                ),
                validator: (v) => (v == null || v.length < 8) ? t.passwordTooShort : null,
                onFieldSubmitted: (_) => _submit(),
              ),
              if (_signUp) ...[
                const SizedBox(height: 8),
                TermsAgreement(value: _agreed, onChanged: (v) => setState(() => _agreed = v), showError: _triedSignUp),
              ],
              if (!_signUp)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => ForgotPasswordScreen(initialEmail: _email.text.trim())),
                    ),
                    child: Text(t.forgotPassword),
                  ),
                ),
              if (_notice != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Icon(Icons.info_outline_rounded, color: AppColors.ink, size: 20),
                    const SizedBox(width: 10),
                    Expanded(child: Text(_notice!, style: const TextStyle(fontSize: 14, color: AppColors.ink, height: 1.45))),
                  ]),
                ),
              ],
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _busy ? null : _submit,
                child: _busy
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                    : Text(_signUp ? t.signUp : t.signIn),
              ),
              const SizedBox(height: 10),
              TextButton(
                onPressed: _busy ? null : () => setState(() {
                  _signUp = !_signUp;
                  _notice = null;
                }),
                child: Text(_signUp ? t.haveAccount : t.noAccount),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "دنت باس." with the mint full stop.
class _Logo extends StatelessWidget {
  const _Logo({this.light = false});
  final bool light;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return Text.rich(
      TextSpan(children: [
        TextSpan(text: t.appName),
        const TextSpan(text: '.', style: TextStyle(color: AppColors.mint)),
      ]),
      style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: light ? Colors.white : AppColors.ink, letterSpacing: -0.3),
    );
  }
}

class _GoogleButton extends StatelessWidget {
  const _GoogleButton({required this.label, required this.onTap});
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => OutlinedButton(
        onPressed: onTap,
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          // Google's "G" in its four colours, drawn here so no image is fetched
          const SizedBox(width: 20, height: 20, child: CustomPaint(painter: _GoogleG())),
          const SizedBox(width: 12),
          Text(label),
        ]),
      );
}

class _GoogleG extends CustomPainter {
  const _GoogleG();

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2;
    final c = Offset(r, r);
    final stroke = size.width * 0.2;
    final rect = Rect.fromCircle(center: c, radius: r - stroke / 2);
    Paint p(int color) => Paint()
      ..color = Color(color)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    const d = 3.14159265 / 180;
    canvas.drawArc(rect, -40 * d, -95 * d, false, p(0xFFEA4335)); // red, top
    canvas.drawArc(rect, -135 * d, -90 * d, false, p(0xFFFBBC05)); // yellow, left
    canvas.drawArc(rect, -225 * d, -90 * d, false, p(0xFF34A853)); // green, bottom
    canvas.drawArc(rect, -315 * d, -45 * d, false, p(0xFF4285F4)); // blue, lower right
    canvas.drawRect(Rect.fromLTWH(r, r - stroke / 2, r - stroke / 4, stroke), Paint()..color = const Color(0xFF4285F4));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// The first thing a signed-out visitor sees: dark, with the three things DentPass
/// is for floating gently, and one swipe to start.
class _Welcome extends StatefulWidget {
  const _Welcome({super.key, required this.onStart, required this.onSignIn});
  final VoidCallback onStart;
  final VoidCallback onSignIn;

  @override
  State<_Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends State<_Welcome> with SingleTickerProviderStateMixin {
  late final AnimationController _float = AnimationController(vsync: this, duration: const Duration(seconds: 6));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The three pictures are ready before the cards appear
    for (final k in const [SlotKind.course, SlotKind.rent, SlotKind.observe]) {
      precacheImage(AssetImage(kindStyle(k).art), context);
    }
    // Still for people who turned motion off
    if (MediaQuery.of(context).disableAnimations) {
      _float.stop();
    } else if (!_float.isAnimating) {
      _float.repeat();
    }
  }

  @override
  void dispose() {
    _float.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: AppColors.ink,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 14, 10, 0),
                child: Row(children: [
                  const _Logo(light: true),
                  const Spacer(),
                  Theme(
                    data: Theme.of(context).copyWith(
                      textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: Colors.white)),
                    ),
                    child: const LanguageSwitchButton(),
                  ),
                ]),
              ),
              Expanded(child: _FloatingCards(float: _float)),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(t.welcomeTitle,
                      style: const TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w800, height: 1.25, letterSpacing: -0.5)),
                  const SizedBox(height: 12),
                  Text(t.authIntro, style: const TextStyle(color: Color(0xFFB9C4CD), fontSize: 16, height: 1.6)),
                  const SizedBox(height: 28),
                  SwipeToStart(label: t.welcomeStart, light: true, onDone: widget.onStart),
                  const SizedBox(height: 6),
                  Center(
                    child: TextButton(
                      style: TextButton.styleFrom(foregroundColor: Colors.white),
                      onPressed: widget.onSignIn,
                      child: Text(t.haveAccount),
                    ),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Observe, course and chair as three tilted cards drifting on their own rhythm.
class _FloatingCards extends StatelessWidget {
  const _FloatingCards({required this.float});
  final Animation<double> float;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth;
      final h = c.maxHeight;
      final card = (w * 0.38).clamp(118.0, 176.0);
      Widget item(SlotKind k, double x, double y, double turn, double phase) => AnimatedBuilder(
            animation: float,
            builder: (context, child) {
              final v = math.sin((float.value + phase) * 2 * math.pi);
              return Positioned(
                left: x * w - card / 2,
                top: y * h - card * 0.6 + v * 8,
                child: Transform.rotate(angle: turn + v * 0.02, child: child),
              );
            },
            child: _ArtCard(kind: k, size: card, label: kindName(t, k)),
          );
      return Stack(clipBehavior: Clip.none, children: [
        // A soft mint glow behind the cards
        Positioned(
          left: w * 0.5 - h * 0.35,
          top: h * 0.15,
          child: Container(
            width: h * 0.7,
            height: h * 0.7,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(colors: [AppColors.mint.withValues(alpha: 0.22), AppColors.mint.withValues(alpha: 0)]),
            ),
          ),
        ),
        item(SlotKind.course, 0.27, 0.38, -0.12, 0.0),
        item(SlotKind.rent, 0.74, 0.44, 0.1, 0.33),
        item(SlotKind.observe, 0.5, 0.76, -0.03, 0.66),
        if (h > 260)
          AnimatedBuilder(
            animation: float,
            builder: (context, child) => Positioned(
              left: 16,
              right: 16,
              top: h * 0.06 + math.cos(float.value * 2 * math.pi) * 5,
              child: Center(child: child),
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(color: AppColors.mint, borderRadius: BorderRadius.circular(999)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.verified_rounded, size: 16, color: AppColors.ink),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(t.welcomeChip,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: AppColors.ink, fontWeight: FontWeight.w800, fontSize: 12.5)),
                ),
              ]),
            ),
          ),
      ]);
    });
  }
}

class _ArtCard extends StatelessWidget {
  const _ArtCard({required this.kind, required this.size, required this.label});
  final SlotKind kind;
  final double size;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(26),
          boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 30, offset: Offset(0, 16))],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            height: size * 0.72,
            decoration: BoxDecoration(color: AppColors.studio, borderRadius: BorderRadius.circular(20)),
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Image.asset(kindStyle(kind).art, fit: BoxFit.contain, excludeFromSemantics: true),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: AppColors.ink)),
          ),
        ]),
      );
}

/// The slot someone shared, shown above sign-up: what it is, when, where, the price.
class _SharedSlotPreview extends StatefulWidget {
  const _SharedSlotPreview({required this.slotId});
  final String slotId;

  @override
  State<_SharedSlotPreview> createState() => _SharedSlotPreviewState();
}

class _SharedSlotPreviewState extends State<_SharedSlotPreview> {
  late final Future<Slot?> _slot = repo.publicSlot(widget.slotId).catchError((_) => null);

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return FutureBuilder<Slot?>(
      future: _slot,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) return const SizedBox(height: 120);
        final slot = snap.data;
        if (slot == null) {
          return Text(t.sharedSlotGone, style: const TextStyle(fontSize: 16, height: 1.5, color: AppColors.body));
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(t.sharedSlotIntro, style: const TextStyle(fontSize: 16, height: 1.5, color: AppColors.body)),
          const SizedBox(height: 12),
          IgnorePointer(child: SlotCard(slot: slot, onTap: () {})),
          if (slot.description.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(slot.description, maxLines: 4, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 14, height: 1.5, color: AppColors.body)),
          ],
        ]);
      },
    );
  }
}
