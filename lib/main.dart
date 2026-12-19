import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'auth.dart';
import 'brand.dart';
import 'pos.dart';
import 'dashboard.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const url = String.fromEnvironment('SUPABASE_URL');
  const key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  AccountService? accounts;
  final uri = Uri.tryParse(url);
  if (uri != null &&
      uri.scheme == 'https' &&
      uri.host.isNotEmpty &&
      key.isNotEmpty &&
      !key.startsWith('sb_secret_')) {
    try {
      final client = await Supabase.initialize(url: url, publishableKey: key);
      accounts = SupabaseAccounts(client.client.auth);
    } catch (e) {
      debugPrint('Supabase initialization failed (${e.runtimeType}).');
    }
  }
  runApp(
    ProviderScope(
      overrides: [
        accountsProvider.overrideWithValue(accounts),
        if (accounts != null)
          restaurantProvider.overrideWithValue(
            SupabaseRestaurant(Supabase.instance.client),
          ),
      ],
      child: const RestaurantPosApp(),
    ),
  );
}

class RestaurantPosApp extends StatelessWidget {
  const RestaurantPosApp({super.key});
  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Color(0xffd8dce7)),
    );
    return MaterialApp(
      title: 'Restaurant POS',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: blue,
        ).copyWith(primary: blue, onSurface: ink),
        scaffoldBackgroundColor: Colors.white,
        inputDecorationTheme: InputDecorationTheme(
          hintStyle: const TextStyle(color: Color(0xff858ba0), fontSize: 15),
          prefixIconColor: muted,
          suffixIconColor: muted,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 18,
          ),
          enabledBorder: border,
          border: border,
          focusedBorder: border.copyWith(
            borderSide: const BorderSide(color: blue, width: 1.6),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(56),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            textStyle: const TextStyle(
              fontFamily: 'Roboto',
              fontWeight: FontWeight.bold,
              fontSize: 16,
            ),
          ),
        ),
      ),
      home: const AccountPage(),
    );
  }
}

class AccountPage extends ConsumerWidget {
  const AccountPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(emailProvider);
    ref.listen(emailProvider, (before, after) {
      if (before?.value != null && before?.value != after.value) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    });
    final email = session.value;
    if (email != null) {
      return Dashboard(email, key: ValueKey(email));
    }
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 880;
          return Row(
            children: [
              if (wide)
                Expanded(
                  flex: 47,
                  child: ColoredBox(
                    color: lavender,
                    child: SafeArea(
                      child: Column(
                        children: [
                          const Align(
                            alignment: Alignment.topLeft,
                            child: Padding(
                              padding: EdgeInsets.fromLTRB(38, 34, 0, 0),
                              child: Brand(),
                            ),
                          ),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 28,
                                vertical: 12,
                              ),
                              child: SvgPicture.asset(
                                'assets/chef.svg',
                                width: 540,
                              ),
                            ),
                          ),
                          if (box.maxHeight > 520)
                            const Padding(
                              padding: EdgeInsets.fromLTRB(22, 0, 22, 48),
                              child: Text(
                                'Ready for service?',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: blue,
                                  fontSize: 34,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: -1.2,
                                ),
                              ),
                            ),
                          SizedBox(
                            height: 38,
                            child: CustomPaint(
                              size: Size.infinite,
                              painter: _Checks(),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              Expanded(
                flex: 53,
                child: SafeArea(
                  child: Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 32,
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 414),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (!wide) ...[
                              const Brand(),
                              const SizedBox(height: 46),
                            ],
                            session.when(
                              data: (_) => const Credentials(),

                              loading: () => const Center(
                                child: CircularProgressIndicator(),
                              ),
                              error: (_, _) => const Credentials(),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Checks extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = blue;
    for (int i = 0; i * 19 < size.width; i++) {
      canvas.drawRect(
        Rect.fromLTWH(i * 19.0, i.isEven ? 0 : 19, 19, 19),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Checks oldDelegate) => false;
}

const heading = TextStyle(
  fontSize: 36,
  fontWeight: FontWeight.w900,
  color: ink,
  letterSpacing: -1.25,
  height: 1.2,
);
const description = TextStyle(fontSize: 16, color: muted, height: 1.5);

class Credentials extends ConsumerStatefulWidget {
  const Credentials({super.key});
  @override
  ConsumerState<Credentials> createState() => _CredentialsState();
}

class _CredentialsState extends ConsumerState<Credentials> {
  final form = GlobalKey<FormState>();
  final email = TextEditingController(),
      password = TextEditingController(),
      restaurant = TextEditingController();
  bool register = false, hide = true, confirm = false;
  @override
  void dispose() {
    email.dispose();
    password.dispose();
    restaurant.dispose();
    super.dispose();
  }

  String? pending;
  Future<void> resend() async {
    final address = pending;
    if (address == null) return;
    setState(() => confirm = false);
    final sent = await ref.read(actionProvider.notifier).run((service) async {
      await service.resend(address);
      return true;
    });
    if (mounted && pending == address) setState(() => confirm = sent);
  }

  void switchForm({bool sent = false}) {
    ref.read(actionProvider.notifier).clear();
    FocusScope.of(context).unfocus();
    final address = email.text.trim();
    form.currentState?.reset();
    email.text = address;
    password.clear();
    setState(() {
      register = !register;
      hide = true;
      confirm = sent;
      pending = sent ? address : null;
    });
  }

  Future<void> submit() async {
    if (ref.read(actionProvider).isLoading || !form.currentState!.validate()) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => confirm = false);
    final submittedEmail = email.text.trim();
    final sent = await ref.read(actionProvider.notifier).run((service) async {
      if (register) {
        return service.register(
          email.text.trim(),
          password.text,
          restaurant.text.trim(),
        );
      }
      await service.login(email.text.trim(), password.text);
      return false;
    });
    if (!mounted) return;
    if (sent) {
      switchForm(sent: true);
    } else if (ref.read(actionProvider).error is PendingEmail) {
      setState(() => pending = submittedEmail);
    }
  }

  Widget field(
    String label,
    String hint,
    IconData icon,
    TextEditingController controller,
    String? Function(String?) validate, {
    bool secret = false,
    bool address = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
          ),
          const SizedBox(height: 8),
          TextFormField(
            key: ValueKey(label),
            controller: controller,
            readOnly: ref.watch(actionProvider).isLoading,
            onChanged: address
                ? (_) {
                    if (pending != null) {
                      ref.read(actionProvider.notifier).clear();
                      setState(() {
                        pending = null;
                        confirm = false;
                      });
                    }
                  }
                : null,
            validator: validate,
            obscureText: secret && hide,
            autocorrect: false,
            enableSuggestions: !secret,
            keyboardType: address
                ? TextInputType.emailAddress
                : secret
                ? TextInputType.visiblePassword
                : TextInputType.text,
            autofillHints: [
              address
                  ? AutofillHints.email
                  : secret
                  ? (register
                        ? AutofillHints.newPassword
                        : AutofillHints.password)
                  : AutofillHints.organizationName,
            ],
            textInputAction: secret
                ? TextInputAction.done
                : TextInputAction.next,
            onFieldSubmitted: secret ? (_) => submit() : null,
            decoration: InputDecoration(
              hintText: hint,
              prefixIcon: Icon(icon, size: 21),
              errorMaxLines: 3,
              suffixIcon: secret
                  ? IconButton(
                      tooltip: hide ? 'Show password' : 'Hide password',
                      onPressed: () => setState(() => hide = !hide),
                      icon: Icon(
                        hide
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: 21,
                      ),
                    )
                  : null,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final action = ref.watch(actionProvider);
    return AutofillGroup(
      child: Form(
        key: form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(register ? 'Create account' : 'Welcome back', style: heading),
            const SizedBox(height: 10),
            Text(
              register
                  ? 'Set up your restaurant account.'
                  : 'Sign in to your restaurant POS.',
              style: description,
            ),
            const SizedBox(height: 32),
            if (register)
              field(
                'Restaurant name',
                'Your restaurant',
                Icons.storefront_outlined,
                restaurant,
                (v) => v!.trim().isEmpty ? 'Enter your restaurant name' : null,
              ),
            field(
              'Email address',
              'you@restaurant.com',
              Icons.mail_outline_rounded,
              email,
              (v) => RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(v!.trim())
                  ? null
                  : 'Enter a valid email address',
              address: true,
            ),
            field(
              'Password',
              register ? 'At least 8 characters' : 'Enter your password',
              Icons.lock_outline_rounded,
              password,
              (v) => v!.isEmpty
                  ? 'Enter your password'
                  : register && v.length < 8
                  ? 'Use at least 8 characters'
                  : null,
              secret: true,
            ),
            if (action.hasError || confirm)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    confirm
                        ? 'Check your inbox and confirm your email before signing in.'
                        : action.error.toString(),
                    style: TextStyle(
                      color: confirm
                          ? blue
                          : Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ),
            if (pending != null)
              TextButton(
                onPressed: action.isLoading ? null : resend,
                child: const Text('Resend confirmation email'),
              ),
            const SizedBox(height: 6),
            FilledButton(
              onPressed: action.isLoading ? null : submit,
              child: action.isLoading
                  ? const SizedBox.square(
                      dimension: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(register ? 'Create account' : 'Sign in'),
                        const SizedBox(width: 10),
                        const Icon(Icons.arrow_forward_rounded, size: 20),
                      ],
                    ),
            ),
            const SizedBox(height: 18),
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  register
                      ? 'Already have an account?'
                      : "Don't have an account?",
                  style: const TextStyle(color: muted, fontSize: 15),
                ),
                TextButton(
                  onPressed: action.isLoading ? null : () => switchForm(),
                  child: Text(
                    register ? 'Sign in' : 'Create account',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
