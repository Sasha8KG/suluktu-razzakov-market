import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AuthPage extends StatefulWidget {
  const AuthPage({super.key});

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();

  bool _register = false;
  bool _awaitingEmailCode = false;
  bool _busy = false;
  bool _hidePassword = true;
  String? _message;
  String _language = 'ky';
  String _tr(String ky, String ru, String uz, String tg) => _language == 'ru' ? ru : _language == 'uz' ? uz : _language == 'tg' ? tg : ky;
  Future<void> _changeLanguage(String? value) async { if (value == null) return; setState(() => _language = value); final prefs = await SharedPreferences.getInstance(); await prefs.setString('market_language', value); }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final auth = Supabase.instance.client.auth;
      if (_register) {
        final response = await auth.signUp(
          email: _email.text.trim(),
          password: _password.text,
        );
        if (!mounted) return;
        if (response.session == null) {
          setState(() {
            _awaitingEmailCode = true;
            _message = 'Электрондук почтаңызга 6 орундуу ырастоо коду жөнөтүлдү.';
          });
        }
      } else {
        await auth.signInWithPassword(
          email: _email.text.trim(),
          password: _password.text,
        );
      }
    } on AuthException catch (error) {
      if (mounted) setState(() => _message = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _message =
            'Туташуу ишке ашкан жок. Интернетти жана Supabase жөндөөлөрүн текшериңиз.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifyEmailCode() async {
    final code = _code.text.trim();
    if (code.length != 6) {
      setState(() => _message = _tr('6 орундуу кодду толук жазыңыз.','Введите все 6 цифр кода.','6 xonali kodni to‘liq kiriting.','Ҳамаи 6 рақами рамзро ворид кунед.'));
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await Supabase.instance.client.auth.verifyOTP(
        email: _email.text.trim(),
        token: code,
        type: OtpType.signup,
      );
      // Supabase auth state listener opens the marketplace after verification.
    } on AuthException catch (error) {
      if (mounted) setState(() => _message = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _message =
            'Кодду текшерүү ишке ашкан жок. Интернетти текшериңиз.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resendEmailCode() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await Supabase.instance.client.auth.resend(
        type: OtpType.signup,
        email: _email.text.trim(),
      );
      if (mounted) {
        setState(() => _message =
            'Жаңы 6 орундуу код электрондук почтаңызга жөнөтүлдү.');
      }
    } on AuthException catch (error) {
      if (mounted) setState(() => _message = error.message);
    } catch (_) {
      if (mounted) setState(() => _message = 'Кодду кайра жөнөтүү ишке ашкан жок.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resetPassword() async {
    final email = _email.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      setState(() => _message = 'Адегенде электрондук почтаңызды жазыңыз.');
      return;
    }
    try {
      await Supabase.instance.client.auth.resetPasswordForEmail(email);
      if (mounted) {
        setState(() => _message =
            'Сырсөздү калыбына келтирүү шилтемеси почтаңызга жөнөтүлдү.');
      }
    } on AuthException catch (error) {
      if (mounted) setState(() => _message = error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = _awaitingEmailCode ? _tr('Электрондук почтаны ырастоо','Подтверждение почты','Elektron pochtani tasdiqlash','Тасдиқи почтаи электронӣ') : _register ? _tr('Жаңы аккаунт түзүү','Создать аккаунт','Yangi hisob yaratish','Эҷоди ҳисоб') : _tr('Аккаунтка кирүү','Вход в аккаунт','Hisobga kirish','Ворид шудан ба ҳисоб');

    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Align(alignment: Alignment.centerRight, child: DropdownButton<String>(value: _language, underline: const SizedBox.shrink(), items: const [DropdownMenuItem(value:'ky',child:Text('🇰🇬 Кыргызча')),DropdownMenuItem(value:'ru',child:Text('🇷🇺 Русский')),DropdownMenuItem(value:'uz',child:Text('🇺🇿 O‘zbekcha')),DropdownMenuItem(value:'tg',child:Text('🇹🇯 Тоҷикӣ'))], onChanged: _busy ? null : _changeLanguage)),
                  _awaitingEmailCode ? _buildCodeForm(title) : _buildAuthForm(title),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCodeForm(String title) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.mark_email_read_outlined, size: 56),
        const SizedBox(height: 12),
        const Text('МАРКЕТ KG',
            style: TextStyle(fontSize: 27, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        Text(
          'Биз ' + _email.text.trim() +
              ' дарегине 6 орундуу код жөнөттүк. Электрондук почтаңызды текшерип, кодду төмөндө жазыңыз.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 20),
        TextField(
          controller: _code,
          keyboardType: TextInputType.number,
          textAlign: TextAlign.center,
          maxLength: 6,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(6),
          ],
          style: const TextStyle(
              fontSize: 28, letterSpacing: 12, fontWeight: FontWeight.bold),
          decoration: const InputDecoration(
            labelText: _tr('6 орундуу код','6-значный код','6 xonali kod','Рамзи 6-рақама'),
            counterText: '',
            border: OutlineInputBorder(),
          ),
        ),
        if (_message != null) ...[
          const SizedBox(height: 12),
          Text(_message!, textAlign: TextAlign.center,
              style: TextStyle(color: Theme.of(context).colorScheme.primary)),
        ],
        const SizedBox(height: 18),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: _busy ? null : _verifyEmailCode,
            child: _busy
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Text(_tr('Кодду ырастоо','Подтвердить код','Kodni tasdiqlash','Тасдиқи рамз')),
          ),
        ),
        TextButton(
          onPressed: _busy ? null : _resendEmailCode,
          child: const Text(_tr('Кодду кайра жөнөтүү','Отправить код повторно','Kodni qayta yuborish','Аз нав фиристодани рамз')),
        ),
        TextButton(
          onPressed: _busy
              ? null
              : () => setState(() {
                    _awaitingEmailCode = false;
                    _register = true;
                    _message = null;
                    _code.clear();
                  }),
          child: const Text(_tr('Артка кайтуу','Назад','Orqaga','Бозгашт')),
        ),
      ],
    );
  }

  Widget _buildAuthForm(String title) {
    return Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.storefront, size: 56),
          const SizedBox(height: 12),
          const Text('МАРКЕТ KG',
              style: TextStyle(fontSize: 27, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 24),
          TextFormField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            decoration: const InputDecoration(
              labelText: _tr('Электрондук почта','Электронная почта','Elektron pochta','Почтаи электронӣ'),
              prefixIcon: Icon(Icons.email_outlined),
              border: OutlineInputBorder(),
            ),
            validator: (value) {
              final email = value?.trim() ?? '';
              if (!email.contains('@') || !email.contains('.')) {
                return _tr('Электрондук почтаны туура жазыңыз','Введите корректный адрес электронной почты','Elektron pochtani to‘g‘ri kiriting','Суроғаи почтаи электрониро дуруст ворид кунед');
              }
              return null;
            },
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _password,
            obscureText: _hidePassword,
            autofillHints: _register
                ? const [AutofillHints.newPassword]
                : const [AutofillHints.password],
            decoration: InputDecoration(
              labelText: _tr('Сырсөз','Пароль','Parol','Рамз'),
              border: const OutlineInputBorder(),
              prefixIcon: const Icon(Icons.lock_outline),
              suffixIcon: IconButton(
                onPressed: () =>
                    setState(() => _hidePassword = !_hidePassword),
                icon: Icon(
                    _hidePassword ? Icons.visibility : Icons.visibility_off),
              ),
            ),
            validator: (value) {
              if ((value ?? '').length < 6) {
                return _tr('Сырсөз кеминде 6 белгиден турушу керек','Пароль должен содержать не менее 6 символов','Parol kamida 6 belgidan iborat bo‘lishi kerak','Рамз бояд на камтар аз 6 аломат бошад');
              }
              return null;
            },
          ),
          if (!_register)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: _busy ? null : _resetPassword,
                child: const Text(_tr('Сырсөздү унуттуңузбу?','Забыли пароль?','Parolni unutdingizmi?','Рамзро фаромӯш кардед?')),
              ),
            ),
          if (_message != null) ...[
            const SizedBox(height: 12),
            Text(_message!, textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).colorScheme.primary)),
          ],
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _busy ? null : _submit,
              child: _busy
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(_register ? _tr('Катталуу','Зарегистрироваться','Ro‘yxatdan o‘tish','Сабти ном') : _tr('Кирүү','Войти','Kirish','Ворид шудан')),
            ),
          ),
          TextButton(
            onPressed: _busy
                ? null
                : () => setState(() {
                      _register = !_register;
                      _message = null;
                    }),
            child: Text(_register
                ? _tr('Аккаунтуңуз барбы? Кирүү','Уже есть аккаунт? Войти','Hisobingiz bormi? Kirish','Ҳисоб доред? Ворид шавед')
                : _tr('Аккаунтуңуз жокпу? Катталуу','Нет аккаунта? Зарегистрироваться','Hisobingiz yo‘qmi? Ro‘yxatdan o‘ting','Ҳисоб надоред? Сабти ном кунед')),
          ),
        ],
      ),
    );
  }
}
