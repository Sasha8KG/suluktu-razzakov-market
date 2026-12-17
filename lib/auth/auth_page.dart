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
  final _newPassword = TextEditingController();
  final _confirmPassword = TextEditingController();

  bool _register = false;
  bool _awaitingEmailCode = false;
  bool _passwordRecoveryVerified = false;
  bool _busy = false;
  bool _hidePassword = true;
  String? _message;
  String _language = 'ky';

  @override
  void initState() {
    super.initState();
    _loadLanguage();
  }

  Future<void> _loadLanguage() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('market_language');
    if (saved != null && ['ky', 'ru', 'uz', 'tg'].contains(saved) && mounted) {
      setState(() => _language = saved);
    }
  }
  String _tr(String ky, String ru, String uz, String tg) => _language == 'ru' ? ru : _language == 'uz' ? uz : _language == 'tg' ? tg : ky;
  Future<void> _changeLanguage(String? value) async { if (value == null) return; setState(() => _language = value); final prefs = await SharedPreferences.getInstance(); await prefs.setString('market_language', value); }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _code.dispose();
    _newPassword.dispose();
    _confirmPassword.dispose();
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
            _message = _tr(
              'Электрондук почтаңызга ырастоо коду жөнөтүлдү.',
              'На вашу электронную почту отправлен код подтверждения.',
              'Elektron pochtangizga tasdiqlash kodi yuborildi.',
              'Ба почтаи электронии шумо рамзи тасдиқ фиристода шуд.',
            );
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
            _tr(
              'Туташуу ишке ашкан жок. Интернетти жана Supabase жөндөөлөрүн текшериңиз.',
              'Не удалось подключиться. Проверьте интернет и настройки Supabase.',
              'Ulanib bo‘lmadi. Internet va Supabase sozlamalarini tekshiring.',
              'Пайвастшавӣ нашуд. Интернет ва танзимоти Supabase-ро санҷед.',
            ));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifyEmailCode() async {
    final code = _code.text.trim();
    if (!RegExp(r'^\d{6,8}.hasMatch(code)) {
      setState(() => _message = _tr('Кодду толук жазыңыз (6–8 цифра).','Введите код полностью (6–8 цифр).','Kodni to‘liq kiriting (6–8 raqam).','Рамзро пурра ворид кунед (6–8 рақам).'));
      return;
    }
    setState(() { _busy = true; _message = null; });
    try {
      await Supabase.instance.client.auth.verifyOTP(
        email: _email.text.trim(),
        token: code,
        type: _register ? OtpType.signup : OtpType.recovery,
      );
      if (mounted && !_register) {
        setState(() {
          _passwordRecoveryVerified = true;
          _message = _tr(
            'Код туура. Эми жаңы сырсөздү эки жолу жазыңыз.',
            'Код подтверждён. Теперь дважды введите новый пароль.',
            'Kod tasdiqlandi. Endi yangi parolni ikki marta kiriting.',
            'Рамз тасдиқ шуд. Акнун рамзи навро ду маротиба ворид кунед.',
          );
        });
      }
    } on AuthException catch (error) {
      if (mounted) setState(() => _message = error.message);
    } catch (_) {
      if (mounted) setState(() => _message = _tr(
        'Кодду текшерүү ишке ашкан жок. Интернетти текшериңиз.',
        'Не удалось проверить код. Проверьте интернет.',
        'Kodni tekshirib bo‘lmadi. Internetni tekshiring.',
        'Санҷиши рамз иҷро нашуд. Интернетро санҷед.',
      ));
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
        type: _register ? OtpType.signup : OtpType.recovery,
        email: _email.text.trim(),
      );
      if (mounted) {
        setState(() => _message = _tr(
            'Жаңы ырастоо коду электрондук почтаңызга жөнөтүлдү.',
            'Новый код подтверждения отправлен на вашу электронную почту.',
            'Yangi tasdiqlash kodi elektron pochtangizga yuborildi.',
            'Рамзи нави тасдиқ ба почтаи электронии шумо фиристода шуд.',
          ));
      }
    } on AuthException catch (error) {
      if (mounted) setState(() => _message = error.message);
    } catch (_) {
      if (mounted) setState(() => _message = _tr(
        'Кодду кайра жөнөтүү ишке ашкан жок.',
        'Не удалось повторно отправить код.',
        'Kodni qayta yuborib bo‘lmadi.',
        'Рамзро аз нав фиристодан имкон нашуд.',
      ));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resetPassword() async {
    final email = _email.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      setState(() => _message = _tr('Адегенде электрондук почтаңызды жазыңыз.','Сначала введите адрес электронной почты.','Avval elektron pochta manzilingizni kiriting.','Аввал суроғаи почтаи электрониро ворид кунед.'));
      return;
    }
    setState(() { _busy = true; _message = null; });
    try {
      await Supabase.instance.client.auth.resetPasswordForEmail(email);
      if (mounted) setState(() {
        _register = false;
        _awaitingEmailCode = true;
        _passwordRecoveryVerified = false;
        _code.clear();
        _newPassword.clear();
        _confirmPassword.clear();
        _message = _tr(
          'Калыбына келтирүү коду электрондук почтаңызга жөнөтүлдү.',
          'Код восстановления отправлен на вашу почту.',
          'Tiklash kodi elektron pochtangizga yuborildi.',
          'Рамзи барқарорсозӣ ба почтаи шумо фиристода шуд.',
        );
      });
    } on AuthException catch (error) {
      if (mounted) setState(() => _message = error.message);
    } catch (_) {
      if (mounted) setState(() => _message = _tr('Код жөнөтүлгөн жок. Интернетти текшериңиз.','Не удалось отправить код. Проверьте интернет.','Kod yuborilmadi. Internetni tekshiring.','Рамз фиристода нашуд. Интернетро санҷед.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveNewPassword() async {
    if (_newPassword.text.length < 6) {
      setState(() => _message = _tr('Жаңы сырсөз кеминде 6 белгиден турушу керек.','Новый пароль должен содержать не менее 6 символов.','Yangi parol kamida 6 belgidan iborat bo‘lishi kerak.','Рамзи нав бояд на камтар аз 6 аломат бошад.'));
      return;
    }
    if (_newPassword.text != _confirmPassword.text) {
      setState(() => _message = _tr('Сырсөздөр дал келген жок.','Пароли не совпадают.','Parollar mos kelmadi.','Рамзҳо мувофиқат намекунанд.'));
      return;
    }
    setState(() { _busy = true; _message = null; });
    try {
      await Supabase.instance.client.auth.updateUser(UserAttributes(password: _newPassword.text));
      if (mounted) setState(() {
        _awaitingEmailCode = false;
        _passwordRecoveryVerified = false;
        _code.clear();
        _newPassword.clear();
        _confirmPassword.clear();
        _message = _tr('Сырсөз ийгиликтүү өзгөртүлдү. Аккаунтуңуз ачылууда.','Пароль успешно изменён. Открываем аккаунт.','Parol muvaffaqiyatli o‘zgartirildi. Hisob ochilmoqda.','Рамз бомуваффақият иваз шуд. Ҳисоб кушода мешавад.');
      });
    } on AuthException catch (error) {
      if (mounted) setState(() => _message = error.message);
    } catch (_) {
      if (mounted) setState(() => _message = _tr('Жаңы сырсөздү сактоо ишке ашкан жок.','Не удалось сохранить новый пароль.','Yangi parolni saqlab bo‘lmadi.','Захира кардани рамзи нав иҷро нашуд.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = _passwordRecoveryVerified ? _tr('Жаңы сырсөз','Новый пароль','Yangi parol','Рамзи нав') : _awaitingEmailCode ? (_register ? _tr('Электрондук почтаны ырастоо','Подтверждение почты','Elektron pochtani tasdiqlash','Тасдиқи почтаи электронӣ') : _tr('Сырсөздү калыбына келтирүү','Восстановление пароля','Parolni tiklash','Барқарорсозии рамз')) : _register ? _tr('Жаңы аккаунт түзүү','Создать аккаунт','Yangi hisob yaratish','Эҷоди ҳисоб') : _tr('Аккаунтка кирүү','Вход в аккаунт','Hisobga kirish','Ворид шудан ба ҳисоб');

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
                  if (_passwordRecoveryVerified) _buildNewPasswordForm(title) else if (_awaitingEmailCode) _buildCodeForm(title) else _buildAuthForm(title),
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
          _tr(
            'Биз ${_email.text.trim()} дарегине ырастоо кодун жөнөттүк. Электрондук почтаңызды текшерип, кодду төмөндө жазыңыз.',
            'Мы отправили код подтверждения на ${_email.text.trim()}. Проверьте почту и введите его ниже.',
            '${_email.text.trim()} manziliga tasdiqlash kodi yuborildi. Pochtangizni tekshirib, kodni quyida kiriting.',
            'Мо ба ${_email.text.trim()} рамзи тасдиқ фиристодем. Почтаро санҷида, рамзро дар поён ворид кунед.',
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 20),
        TextField(
          controller: _code,
          keyboardType: TextInputType.number,
          textAlign: TextAlign.center,
          maxLength: 8,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(8),
          ],
          style: const TextStyle(
              fontSize: 28, letterSpacing: 12, fontWeight: FontWeight.bold),
          decoration: InputDecoration(
            labelText: _tr('Ырастоо коду','Код подтверждения','Tasdiqlash kodi','Рамзи тасдиқ'),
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
                : Text(_tr('Кодду ырастоо','Подтвердить код','Kodni tasdiqlash','Тасдиқи рамз')),
          ),
        ),
        TextButton(
          onPressed: _busy ? null : _resendEmailCode,
          child: Text(_tr('Кодду кайра жөнөтүү','Отправить код повторно','Kodni qayta yuborish','Аз нав фиристодани рамз')),
        ),
        TextButton(
          onPressed: _busy
              ? null
              : () => setState(() {
                    _awaitingEmailCode = false;
                    _message = null;
                    _code.clear();
                  }),
          child: Text(_tr('Артка кайтуу','Назад','Orqaga','Бозгашт')),
        ),
      ],
    );
  }

  Widget _buildNewPasswordForm(String title) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      const Icon(Icons.lock_reset, size: 56),
      const SizedBox(height: 12),
      const Text('МАРКЕТ KG', style: TextStyle(fontSize: 27, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      Text(title, style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 12),
      Text(_tr('Код ырасталды. Жаңы сырсөздү киргизиңиз.','Код подтверждён. Введите новый пароль.','Kod tasdiqlandi. Yangi parolni kiriting.','Рамз тасдиқ шуд. Рамзи навро ворид кунед.')),
      const SizedBox(height: 18),
      TextField(controller: _newPassword, obscureText: true, decoration: InputDecoration(labelText: _tr('Жаңы сырсөз','Новый пароль','Yangi parol','Рамзи нав'), border: const OutlineInputBorder(), prefixIcon: const Icon(Icons.lock_outline))),
      const SizedBox(height: 12),
      TextField(controller: _confirmPassword, obscureText: true, decoration: InputDecoration(labelText: _tr('Жаңы сырсөздү кайталаңыз','Повторите новый пароль','Yangi parolni takrorlang','Рамзи навро такрор кунед'), border: const OutlineInputBorder(), prefixIcon: const Icon(Icons.lock_outline))),
      if (_message != null) ...[const SizedBox(height: 12), Text(_message!, textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).colorScheme.primary))],
      const SizedBox(height: 18),
      SizedBox(width: double.infinity, child: FilledButton(onPressed: _busy ? null : _saveNewPassword, child: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : Text(_tr('Сырсөздү өзгөртүү','Изменить пароль','Parolni o‘zgartirish','Иваз кардани рамз')))),
    ]);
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
            decoration: InputDecoration(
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
                child: Text(_tr('Сырсөздү унуттуңузбу?','Забыли пароль?','Parolni unutdingizmi?','Рамзро фаромӯш кардед?')),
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
).hasMatch(code)) {
      setState(() => _message = _tr('6 орундуу кодду толук жазыңыз.','Введите все 6 цифр кода.','6 xonali kodni to‘liq kiriting.','Ҳамаи 6 рақами рамзро ворид кунед.'));
      return;
    }
    setState(() { _busy = true; _message = null; });
    try {
      await Supabase.instance.client.auth.verifyOTP(
        email: _email.text.trim(),
        token: code,
        type: _register ? OtpType.signup : OtpType.recovery,
      );
      if (mounted && !_register) {
        setState(() {
          _passwordRecoveryVerified = true;
          _message = _tr(
            'Код туура. Эми жаңы сырсөздү эки жолу жазыңыз.',
            'Код подтверждён. Теперь дважды введите новый пароль.',
            'Kod tasdiqlandi. Endi yangi parolni ikki marta kiriting.',
            'Рамз тасдиқ шуд. Акнун рамзи навро ду маротиба ворид кунед.',
          );
        });
      }
    } on AuthException catch (error) {
      if (mounted) setState(() => _message = error.message);
    } catch (_) {
      if (mounted) setState(() => _message = _tr(
        'Кодду текшерүү ишке ашкан жок. Интернетти текшериңиз.',
        'Не удалось проверить код. Проверьте интернет.',
        'Kodni tekshirib bo‘lmadi. Internetni tekshiring.',
        'Санҷиши рамз иҷро нашуд. Интернетро санҷед.',
      ));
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
        type: _register ? OtpType.signup : OtpType.recovery,
        email: _email.text.trim(),
      );
      if (mounted) {
        setState(() => _message = _tr(
            'Жаңы 6 орундуу код электрондук почтаңызга жөнөтүлдү.',
            'Новый шестизначный код отправлен на вашу электронную почту.',
            'Yangi 6 xonali kod elektron pochtangizga yuborildi.',
            'Рамзи нави 6-рақама ба почтаи электронии шумо фиристода шуд.',
          ));
      }
    } on AuthException catch (error) {
      if (mounted) setState(() => _message = error.message);
    } catch (_) {
      if (mounted) setState(() => _message = _tr(
        'Кодду кайра жөнөтүү ишке ашкан жок.',
        'Не удалось повторно отправить код.',
        'Kodni qayta yuborib bo‘lmadi.',
        'Рамзро аз нав фиристодан имкон нашуд.',
      ));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resetPassword() async {
    final email = _email.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      setState(() => _message = _tr('Адегенде электрондук почтаңызды жазыңыз.','Сначала введите адрес электронной почты.','Avval elektron pochta manzilingizni kiriting.','Аввал суроғаи почтаи электрониро ворид кунед.'));
      return;
    }
    setState(() { _busy = true; _message = null; });
    try {
      await Supabase.instance.client.auth.resetPasswordForEmail(email);
      if (mounted) setState(() {
        _register = false;
        _awaitingEmailCode = true;
        _passwordRecoveryVerified = false;
        _code.clear();
        _newPassword.clear();
        _confirmPassword.clear();
        _message = _tr(
          'Калыбына келтирүү коду электрондук почтаңызга жөнөтүлдү.',
          'Шестизначный код восстановления отправлен на вашу почту.',
          'Tiklash kodi elektron pochtangizga yuborildi.',
          'Рамзи барқарорсозӣ ба почтаи шумо фиристода шуд.',
        );
      });
    } on AuthException catch (error) {
      if (mounted) setState(() => _message = error.message);
    } catch (_) {
      if (mounted) setState(() => _message = _tr('Код жөнөтүлгөн жок. Интернетти текшериңиз.','Не удалось отправить код. Проверьте интернет.','Kod yuborilmadi. Internetni tekshiring.','Рамз фиристода нашуд. Интернетро санҷед.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveNewPassword() async {
    if (_newPassword.text.length < 6) {
      setState(() => _message = _tr('Жаңы сырсөз кеминде 6 белгиден турушу керек.','Новый пароль должен содержать не менее 6 символов.','Yangi parol kamida 6 belgidan iborat bo‘lishi kerak.','Рамзи нав бояд на камтар аз 6 аломат бошад.'));
      return;
    }
    if (_newPassword.text != _confirmPassword.text) {
      setState(() => _message = _tr('Сырсөздөр дал келген жок.','Пароли не совпадают.','Parollar mos kelmadi.','Рамзҳо мувофиқат намекунанд.'));
      return;
    }
    setState(() { _busy = true; _message = null; });
    try {
      await Supabase.instance.client.auth.updateUser(UserAttributes(password: _newPassword.text));
      if (mounted) setState(() {
        _awaitingEmailCode = false;
        _passwordRecoveryVerified = false;
        _code.clear();
        _newPassword.clear();
        _confirmPassword.clear();
        _message = _tr('Сырсөз ийгиликтүү өзгөртүлдү. Аккаунтуңуз ачылууда.','Пароль успешно изменён. Открываем аккаунт.','Parol muvaffaqiyatli o‘zgartirildi. Hisob ochilmoqda.','Рамз бомуваффақият иваз шуд. Ҳисоб кушода мешавад.');
      });
    } on AuthException catch (error) {
      if (mounted) setState(() => _message = error.message);
    } catch (_) {
      if (mounted) setState(() => _message = _tr('Жаңы сырсөздү сактоо ишке ашкан жок.','Не удалось сохранить новый пароль.','Yangi parolni saqlab bo‘lmadi.','Захира кардани рамзи нав иҷро нашуд.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = _passwordRecoveryVerified ? _tr('Жаңы сырсөз','Новый пароль','Yangi parol','Рамзи нав') : _awaitingEmailCode ? (_register ? _tr('Электрондук почтаны ырастоо','Подтверждение почты','Elektron pochtani tasdiqlash','Тасдиқи почтаи электронӣ') : _tr('Сырсөздү калыбына келтирүү','Восстановление пароля','Parolni tiklash','Барқарорсозии рамз')) : _register ? _tr('Жаңы аккаунт түзүү','Создать аккаунт','Yangi hisob yaratish','Эҷоди ҳисоб') : _tr('Аккаунтка кирүү','Вход в аккаунт','Hisobga kirish','Ворид шудан ба ҳисоб');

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
                  if (_passwordRecoveryVerified) _buildNewPasswordForm(title) else if (_awaitingEmailCode) _buildCodeForm(title) else _buildAuthForm(title),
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
          _tr(
            'Биз ${_email.text.trim()} дарегине 6 орундуу код жөнөттүк. Электрондук почтаңызды текшерип, кодду төмөндө жазыңыз.',
            'Мы отправили шестизначный код на ${_email.text.trim()}. Проверьте почту и введите код ниже.',
            '${_email.text.trim()} manziliga 6 xonali kod yubordik. Pochtangizni tekshirib, kodni quyida kiriting.',
            'Мо ба ${_email.text.trim()} рамзи 6-рақама фиристодем. Почтаро санҷида, рамзро дар поён ворид кунед.',
          ),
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
          decoration: InputDecoration(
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
                : Text(_tr('Кодду ырастоо','Подтвердить код','Kodni tasdiqlash','Тасдиқи рамз')),
          ),
        ),
        TextButton(
          onPressed: _busy ? null : _resendEmailCode,
          child: Text(_tr('Кодду кайра жөнөтүү','Отправить код повторно','Kodni qayta yuborish','Аз нав фиристодани рамз')),
        ),
        TextButton(
          onPressed: _busy
              ? null
              : () => setState(() {
                    _awaitingEmailCode = false;
                    _message = null;
                    _code.clear();
                  }),
          child: Text(_tr('Артка кайтуу','Назад','Orqaga','Бозгашт')),
        ),
      ],
    );
  }

  Widget _buildNewPasswordForm(String title) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      const Icon(Icons.lock_reset, size: 56),
      const SizedBox(height: 12),
      const Text('МАРКЕТ KG', style: TextStyle(fontSize: 27, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      Text(title, style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 12),
      Text(_tr('Код ырасталды. Жаңы сырсөздү киргизиңиз.','Код подтверждён. Введите новый пароль.','Kod tasdiqlandi. Yangi parolni kiriting.','Рамз тасдиқ шуд. Рамзи навро ворид кунед.')),
      const SizedBox(height: 18),
      TextField(controller: _newPassword, obscureText: true, decoration: InputDecoration(labelText: _tr('Жаңы сырсөз','Новый пароль','Yangi parol','Рамзи нав'), border: const OutlineInputBorder(), prefixIcon: const Icon(Icons.lock_outline))),
      const SizedBox(height: 12),
      TextField(controller: _confirmPassword, obscureText: true, decoration: InputDecoration(labelText: _tr('Жаңы сырсөздү кайталаңыз','Повторите новый пароль','Yangi parolni takrorlang','Рамзи навро такрор кунед'), border: const OutlineInputBorder(), prefixIcon: const Icon(Icons.lock_outline))),
      if (_message != null) ...[const SizedBox(height: 12), Text(_message!, textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).colorScheme.primary))],
      const SizedBox(height: 18),
      SizedBox(width: double.infinity, child: FilledButton(onPressed: _busy ? null : _saveNewPassword, child: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : Text(_tr('Сырсөздү өзгөртүү','Изменить пароль','Parolni o‘zgartirish','Иваз кардани рамз')))),
    ]);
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
            decoration: InputDecoration(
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
                child: Text(_tr('Сырсөздү унуттуңузбу?','Забыли пароль?','Parolni unutdingizmi?','Рамзро фаромӯш кардед?')),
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
