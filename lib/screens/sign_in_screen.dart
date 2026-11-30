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
                  style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w600, height: 1.35)),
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

/// "دنت باس." with the full stop in glove indigo.
class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return Text.rich(
      TextSpan(children: [
        TextSpan(text: t.appName),
        const TextSpan(text: '.', style: TextStyle(color: AppColors.glove)),
      ]),
      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: AppColors.ink),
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

/// The first thing a signed-out visitor sees: a clinic that builds itself. The room appears,
/// the chair rises, the lamp swings in and lights up, the tray slides over, then a student and a
/// dentist walk in, and the four things DentPass is for pop up beside what they belong to.
class _Welcome extends StatefulWidget {
  const _Welcome({super.key, required this.onStart, required this.onSignIn});
  final VoidCallback onStart;
  final VoidCallback onSignIn;

  @override
  State<_Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends State<_Welcome> with TickerProviderStateMixin {
  late final AnimationController _build = AnimationController(vsync: this, duration: const Duration(milliseconds: 3400));
  late final AnimationController _idle = AnimationController(vsync: this, duration: const Duration(seconds: 4));
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    for (final layer in _ClinicScene.layers) {
      precacheImage(AssetImage('assets/art/clinic_$layer.png'), context);
    }
    if (_started) return;
    _started = true;
    // Already built, and still, for people who turned motion off
    if (MediaQuery.of(context).disableAnimations) {
      _build.value = 1;
    } else {
      _build.forward().whenComplete(() {
        if (mounted) _idle.repeat(reverse: true);
      });
    }
  }

  @override
  void dispose() {
    _build.dispose();
    _idle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    // The words come in once the clinic has mostly built
    final words = CurvedAnimation(parent: _build, curve: const Interval(0.55, 0.9, curve: Curves.easeOutCubic));
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: CustomScrollView(slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(0, 10, 0, 20),
                sliver: SliverFillRemaining(
                  hasScrollBody: false,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 22),
                child: Row(children: [
                  const _Logo(),
                  const Spacer(),
                  const LanguageSwitchButton(),
                ]),
              ),
              const SizedBox(height: 22),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: _ClinicScene(timeline: _build, idle: _idle)),
              const SizedBox(height: 44),
              FadeTransition(
                opacity: words,
                child: SlideTransition(
                  position: Tween(begin: const Offset(0, 0.08), end: Offset.zero).animate(words),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text(t.welcomeTitle,
                          style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w600, height: 1.45)),
                      const SizedBox(height: 10),
                      Text(t.authIntro, style: const TextStyle(color: AppColors.body, fontSize: 15.5, height: 1.7)),
                    ]),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              const Spacer(),
              // The two ways in stay at the bottom, where a thumb reaches
              FadeTransition(
                opacity: words,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    FilledButton(onPressed: widget.onStart, child: Text(t.welcomeStart)),
                    const SizedBox(height: 10),
                    OutlinedButton(onPressed: widget.onSignIn, child: Text(t.signIn)),
                  ]),
                ),
              ),
                  ]),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// The clinic illustration in layers (assets/art/clinic_*.png, all drawn on the same 400 x 266
/// frame, source in design/art/clinic.js), each brought in at its own moment.
class _ClinicScene extends StatelessWidget {
  const _ClinicScene({required this.timeline, required this.idle});
  final Animation<double> timeline;
  final Animation<double> idle;

  static const layers = ['room', 'monitor', 'chair', 'light', 'lamp', 'student', 'dentist', 'tray'];

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);

    // A part of the timeline, eased
    Animation<double> at(double from, double to, [Curve curve = Curves.easeOutCubic]) =>
        CurvedAnimation(parent: timeline, curve: Interval(from, to, curve: curve));

    Widget layer(String name) => Positioned.fill(
          child: Image.asset('assets/art/clinic_$name.png', fit: BoxFit.fill, excludeFromSemantics: true, gaplessPlayback: true),
        );

    // Slides in from an offset (share of the scene's size) and fades up
    Widget arrive(String name, Animation<double> a, Offset from, {Animation<double>? fade}) => AnimatedBuilder(
          animation: a,
          builder: (context, child) => Opacity(
            opacity: (fade ?? a).value.clamp(0.0, 1.0),
            child: FractionalTranslation(translation: Offset.lerp(from, Offset.zero, a.value)!, child: child),
          ),
          child: Stack(children: [layer(name)]),
        );

    // People walk in: a slide with a small step bounce
    Widget walkIn(String name, double from, double to, double dx) {
      final a = at(from, to, Curves.easeOutCubic);
      return AnimatedBuilder(
        animation: a,
        builder: (context, child) {
          final step = a.value < 1 ? -(math.sin(a.value * math.pi * 6)).abs() * 0.012 : 0.0;
          return Opacity(
            opacity: Curves.easeOut.transform(a.value),
            child: FractionalTranslation(translation: Offset(dx * (1 - a.value), step), child: child),
          );
        },
        child: Stack(children: [layer(name)]),
      );
    }

    final room = at(0.0, 0.16);
    final lampIn = at(0.28, 0.5, Curves.easeOutBack);
    final lightOn = at(0.5, 0.62, const _Flicker());

    return Semantics(
      image: true,
      label: t.welcomeSceneLabel,
      child: AspectRatio(
        aspectRatio: 400 / 266,
        child: LayoutBuilder(builder: (context, c) {
          final w = c.maxWidth;
          final h = c.maxHeight;
          Widget tag(SlotKind k, double fx, double fy, double from) {
            final a = at(from, math.min(1, from + 0.14), Curves.easeOutBack);
            return AnimatedBuilder(
              animation: Listenable.merge([a, idle]),
              builder: (context, child) {
                final float = math.sin((idle.value + fx) * math.pi) * 3;
                return Positioned(
                  left: fx * w,
                  top: fy * h + float,
                  child: FractionalTranslation(
                    translation: const Offset(-0.5, -0.5),
                    child: Opacity(
                      opacity: a.value.clamp(0.0, 1.0),
                      child: Transform.scale(scale: 0.6 + 0.4 * a.value, child: child),
                    ),
                  ),
                );
              },
              child: _SceneTag(kind: k, label: kindName(t, k)),
            );
          }

          return Stack(fit: StackFit.expand, clipBehavior: Clip.none, children: [
            AnimatedBuilder(
              animation: room,
              builder: (context, child) => Opacity(
                opacity: room.value,
                child: Transform.scale(scale: 0.94 + 0.06 * room.value, child: child),
              ),
              child: Stack(children: [layer('room')]),
            ),
            arrive('monitor', at(0.1, 0.26), const Offset(0, -0.08)),
            arrive('chair', at(0.14, 0.42, Curves.easeOutBack), const Offset(0, 0.32), fade: at(0.14, 0.24)),
            // The light switches on with a little flicker, then breathes gently
            AnimatedBuilder(
              animation: Listenable.merge([lightOn, idle]),
              builder: (context, child) => Opacity(
                opacity: (lightOn.value * (0.85 + 0.15 * idle.value)).clamp(0.0, 1.0),
                child: child,
              ),
              child: Stack(children: [layer('light')]),
            ),
            arrive('lamp', lampIn, const Offset(0.06, -0.42), fade: at(0.28, 0.36)),
            walkIn('student', 0.56, 0.78, -0.42),
            walkIn('dentist', 0.64, 0.86, 0.42),
            arrive('tray', at(0.44, 0.62), const Offset(0.22, 0)),
            // Each label sits by what it belongs to: the screen showing a case, the student,
            // the empty chair and the dentist
            tag(SlotKind.observe, 0.16, 0.05, 0.78),
            tag(SlotKind.course, 0.17, 1.02, 0.82),
            tag(SlotKind.rent, 0.5, 1.02, 0.86),
            tag(SlotKind.cover, 0.82, 1.02, 0.9),
          ]);
        }),
      ),
    );
  }
}

/// Off, a quick blink, then on: how a clinic lamp comes to life.
class _Flicker extends Curve {
  const _Flicker();

  @override
  double transformInternal(double t) {
    if (t < 0.25) return t / 0.25;
    if (t < 0.4) return 0.25;
    if (t < 0.55) return 0.9;
    if (t < 0.65) return 0.45;
    return 1;
  }
}

/// A white label in the scene: the kind's icon on its colour, and its name.
class _SceneTag extends StatelessWidget {
  const _SceneTag({required this.kind, required this.label});
  final SlotKind kind;
  final String label;

  @override
  Widget build(BuildContext context) {
    final ks = kindStyle(kind);
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(4, 4, 12, 4),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(999), boxShadow: softShadow),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(color: ks.tint, shape: BoxShape.circle),
          child: Icon(ks.icon, size: 14, color: ks.ink),
        ),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.ink)),
      ]),
    );
  }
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
