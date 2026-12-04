import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:dentpass/data/areas.dart';
import 'package:dentpass/data/models.dart';
import 'package:dentpass/data/repo.dart';
import 'package:dentpass/l10n/app_localizations.dart';
import 'package:dentpass/screens/info_screens.dart';
import 'package:dentpass/screens/password_screens.dart';
import 'package:dentpass/screens/profile_screen.dart';
import 'package:dentpass/services/shared_link.dart';
import 'package:dentpass/theme.dart';
import 'package:dentpass/ui/format.dart';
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
  // Opened from a shared link: no front door to go back to
  final bool _fromLink = SharedLink.slotId != null;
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
                if (!_fromLink)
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

/// The front door for visitors: why DentPass exists, "what do you need?", the open
/// opportunities to browse without an account, how it works and what we promise.
/// Signing up is only asked for when they want to request a place or host.
/// The clinic that builds itself stays at the top.
class _Welcome extends StatefulWidget {
  const _Welcome({super.key, required this.onStart, required this.onSignIn});
  final VoidCallback onStart;
  final VoidCallback onSignIn;

  @override
  State<_Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends State<_Welcome> with TickerProviderStateMixin {
  late final AnimationController _build = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));
  late final AnimationController _idle = AnimationController(vsync: this, duration: const Duration(seconds: 4));
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    for (final layer in _ClinicScene.layers) {
      precacheImage(AssetImage('assets/art/welcome_$layer.png'), context);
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

  // Nothing to show is fine: the page still explains DentPass and offers sign-up
  late final Future<List<Slot>> _slots = repo.publicSlots().catchError((_) => <Slot>[]);
  final _listKey = GlobalKey();
  _Need? _need;
  String? _area;
  bool _showAll = false;

  void _choose(_Need need) {
    if (need == _Need.host) {
      widget.onStart();
      return;
    }
    setState(() => _need = _need == need ? null : need);
    // Bring the matching list into view
    final ctx = _listKey.currentContext;
    if (ctx != null) Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic);
  }

  bool _fits(Slot s) =>
      (_area == null || s.area == _area) &&
      switch (_need) {
        null || _Need.host => true,
        _Need.learn => s.kind == SlotKind.observe || s.kind == SlotKind.course,
        _Need.chair => s.kind == SlotKind.rent,
        _Need.work => s.kind == SlotKind.cover,
      };

  Future<void> _preview(Slot slot) async {
    final t = AppLocalizations.of(context);
    final request = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
            IgnorePointer(child: SlotCard(slot: slot, onTap: () {})),
            const SizedBox(height: 8),
            FactRow(label: t.when, value: whenText(ctx, slot.startsAt, slot.endsAt)),
            FactRow(label: t.where, value: '${areaName(ctx, slot.area)}\n${t.addressAfterAccept}'),
            if (slot.kind != SlotKind.cover) FactRow(label: t.openTo, value: openToText(t, slot.openTo)),
            if (slot.description.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(slot.description, style: const TextStyle(fontSize: 15, height: 1.6, color: AppColors.body)),
            ],
            const SizedBox(height: 20),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(t.doorSignUpToRequest)),
          ]),
        ),
      ),
    );
    if (request == true) {
      // Opened right after they sign up (and after the email link, if they confirm on this phone)
      await SharedLink.remember(slot.id);
      widget.onStart();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    // The words come in once the clinic has mostly built
    final words = CurvedAnimation(parent: _build, curve: const Interval(0.5, 0.85, curve: Curves.easeOutCubic));
    Widget section(String title) => Padding(
          padding: const EdgeInsets.fromLTRB(24, 34, 24, 14),
          child: Text(title, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w600)),
        );
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: CustomScrollView(slivers: [
              SliverList.list(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 10, 14, 0),
                  child: Row(children: [
                    const _Logo(),
                    const Spacer(),
                    const LanguageSwitchButton(),
                  ]),
                ),
                const SizedBox(height: 14),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 36), child: _ClinicScene(timeline: _build, idle: _idle)),
                const SizedBox(height: 22),
                // Why DentPass exists, in one line, then what it offers
                FadeTransition(
                  opacity: words,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text(t.doorTitle, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w600, height: 1.4)),
                      const SizedBox(height: 10),
                      Text(t.doorLine, style: const TextStyle(color: AppColors.body, fontSize: 15.5, height: 1.65)),
                    ]),
                  ),
                ),
                section(t.doorNeedTitle),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 1.02,
                    children: [
                      for (final n in _Need.values)
                        _NeedTile(need: n, selected: _need == n, onTap: () => _choose(n)),
                    ],
                  ),
                ),
              ]),
              // The open opportunities, browsable without an account
              SliverToBoxAdapter(child: KeyedSubtree(key: _listKey, child: section(t.doorOpenNow))),
              FutureBuilder<List<Slot>>(
                future: _slots,
                builder: (context, snap) {
                  if (snap.connectionState != ConnectionState.done) {
                    return const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(24), child: LoadingView()));
                  }
                  final all = snap.data ?? const <Slot>[];
                  final areas = <String, int>{};
                  for (final s in all) {
                    areas[s.area] = (areas[s.area] ?? 0) + 1;
                  }
                  final areaList = areas.keys.toList()..sort((a, b) => areas[b]!.compareTo(areas[a]!));
                  final shown = all.where(_fits).toList();
                  return SliverList.list(children: [
                    if (areaList.length > 1)
                      SizedBox(
                        height: 48,
                        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 20), children: [
                          for (final a in [null, ...areaList])
                            Padding(
                              padding: const EdgeInsetsDirectional.only(end: 8),
                              child: ChoiceChip(
                                label: Text(a == null ? '${t.doorAllAreas}  ${all.length}' : '${areaName(context, a)}  ${areas[a]}'),
                                selected: _area == a,
                                onSelected: (_) => setState(() => _area = a),
                              ),
                            ),
                        ]),
                      ),
                    const SizedBox(height: 8),
                    if (shown.isEmpty)
                      EmptyView(text: t.doorEmpty)
                    else ...[
                      for (final s in shown.take(_showAll ? 60 : 4))
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                          child: SlotCard(slot: s, onTap: () => _preview(s)),
                        ),
                      if (!_showAll && shown.length > 4)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: OutlinedButton(
                            onPressed: () => setState(() => _showAll = true),
                            child: Text(t.doorShowAll(shown.length)),
                          ),
                        ),
                    ],
                  ]);
                },
              ),
              SliverList.list(children: [
                section(t.doorHowTitle),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(children: [
                    for (final (i, step) in [t.doorStep1, t.doorStep2, t.doorStep3, t.doorStep4, t.doorStep5].indexed)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Row(children: [
                          Container(
                            width: 32,
                            height: 32,
                            alignment: Alignment.center,
                            decoration: const BoxDecoration(color: AppColors.gloveTint, shape: BoxShape.circle),
                            child: Text('${i + 1}', style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.glove)),
                          ),
                          const SizedBox(width: 12),
                          Expanded(child: Text(step, style: const TextStyle(fontSize: 15.5, height: 1.5))),
                        ]),
                      ),
                  ]),
                ),
                section(t.doorPromisesTitle),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)),
                    child: Column(children: [
                      for (final (icon, text) in [
                        (Icons.verified_outlined, t.promisePapers),
                        (Icons.currency_exchange_rounded, t.promiseRefund),
                        (Icons.history_rounded, t.promiseLate),
                        (Icons.pin_outlined, t.promiseCode),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Icon(icon, color: AppColors.nile, size: 22),
                            const SizedBox(width: 12),
                            Expanded(child: Text(text, style: const TextStyle(fontSize: 15, height: 1.5))),
                          ]),
                        ),
                    ]),
                  ),
                ),
                const SizedBox(height: 28),
              ]),
            ]),
          ),
        ),
      ),
      // The two ways in stay at the bottom, where a thumb reaches
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: AppColors.line)),
        ),
        child: SafeArea(
          minimum: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: Row(children: [
            Expanded(child: OutlinedButton(onPressed: widget.onSignIn, child: Text(t.signIn))),
            const SizedBox(width: 10),
            Expanded(flex: 2, child: FilledButton(onPressed: widget.onStart, child: Text(t.welcomeStart))),
          ]),
        ),
      ),
    );
  }
}

/// What a visitor came for. Hosting goes straight to sign-up; the rest filter the list.
enum _Need { learn, chair, work, host }

class _NeedTile extends StatelessWidget {
  const _NeedTile({required this.need, required this.selected, required this.onTap});
  final _Need need;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final (kind, title, line) = switch (need) {
      _Need.learn => (SlotKind.course, t.needLearn, t.needLearnLine),
      _Need.chair => (SlotKind.rent, t.needChair, t.needChairLine),
      _Need.work => (SlotKind.cover, t.needWork, t.needWorkLine),
      _Need.host => (SlotKind.observe, t.needHost, t.needHostLine),
    };
    final ks = kindStyle(kind);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? AppColors.glove : Colors.white,
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Stack(children: [
            PositionedDirectional(
              end: 10,
              bottom: 10,
              child: Opacity(
                opacity: selected ? 0.4 : 1,
                child: Container(
                  width: 60,
                  height: 60,
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(color: ks.tint, shape: BoxShape.circle),
                  child: Image.asset(ks.art, fit: BoxFit.contain, excludeFromSemantics: true),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: selected ? Colors.white : AppColors.ink)),
                const SizedBox(height: 4),
                Text(line,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, height: 1.45, color: selected ? const Color(0xFFDCDAFB) : AppColors.body)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// The clinic illustration in layers (assets/art/welcome_*.png, all drawn on the same frame,
/// source in design/art/clinic.js), each brought in at its own moment.
class _ClinicScene extends StatelessWidget {
  const _ClinicScene({required this.timeline, required this.idle});
  final Animation<double> timeline;
  final Animation<double> idle;

  static const layers = ['room', 'chair', 'light', 'lamp', 'dentist', 'tray'];

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);

    // A part of the timeline, eased
    Animation<double> at(double from, double to, [Curve curve = Curves.easeOutCubic]) =>
        CurvedAnimation(parent: timeline, curve: Interval(from, to, curve: curve));

    Widget layer(String name) => Positioned.fill(
          child: Image.asset('assets/art/welcome_$name.png', fit: BoxFit.fill, excludeFromSemantics: true, gaplessPlayback: true),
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

    final room = at(0.0, 0.2);
    final lightOn = at(0.62, 0.78, const _Flicker());
    final walk = at(0.72, 1.0);

    return Semantics(
      image: true,
      label: t.welcomeSceneLabel,
      child: AspectRatio(
        aspectRatio: 340 / 266,
        child: Stack(fit: StackFit.expand, children: [
          AnimatedBuilder(
            animation: room,
            builder: (context, child) => Opacity(
              opacity: room.value,
              child: Transform.scale(scale: 0.96 + 0.04 * room.value, child: child),
            ),
            child: Stack(children: [layer('room')]),
          ),
          arrive('chair', at(0.12, 0.48, Curves.easeOutBack), const Offset(0, 0.3), fade: at(0.12, 0.24)),
          // The light switches on with a little flicker, then breathes gently
          AnimatedBuilder(
            animation: Listenable.merge([lightOn, idle]),
            builder: (context, child) => Opacity(
              opacity: (lightOn.value * (0.85 + 0.15 * idle.value)).clamp(0.0, 1.0),
              child: child,
            ),
            child: Stack(children: [layer('light')]),
          ),
          arrive('lamp', at(0.36, 0.64, Curves.easeOutBack), const Offset(0.06, -0.42), fade: at(0.36, 0.44)),
          // The dentist walks in, with a small step bounce
          AnimatedBuilder(
            animation: walk,
            builder: (context, child) {
              final step = walk.value < 1 ? -(math.sin(walk.value * math.pi * 6)).abs() * 0.012 : 0.0;
              return Opacity(
                opacity: Curves.easeOut.transform(walk.value),
                child: FractionalTranslation(translation: Offset(0.4 * (1 - walk.value), step), child: child),
              );
            },
            child: Stack(children: [layer('dentist')]),
          ),
          arrive('tray', at(0.55, 0.78), const Offset(0.2, 0)),
        ]),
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
