import 'package:flutter/material.dart';

class AppLocalizations {
  AppLocalizations(this.locale);

  final Locale locale;

  static const supportedLocales = [
    Locale('ky'),
    Locale('ru'),
    Locale('uz'),
    Locale('tg'),
  ];

  static const Map<String, Map<String, String>> _values = {
    'ky': {
      'language': 'Тилди тандоо',
      'welcome': 'Салам! Кош келиңиз',
      'tagline': 'Сатып алыңыз • Сатыңыз • Жакындан табыңыз',
      'search': 'Эмне издеп жатасыз?',
      'categories': 'Категориялар',
      'electronics': 'Электроника',
      'home': 'Үй жана бакча',
      'clothing': 'Кийим-кече',
      'transport': 'Унаа',
      'other': 'Башка',
      'latest': 'Жаңы жарыялар',
      'empty': 'Азырынча жарыялар жок. Биринчи болуп жарыя бериңиз!',
      'addListing': 'Жарыя кошуу',
    },
    'ru': {
      'language': 'Выбрать язык',
      'welcome': 'Здравствуйте! Добро пожаловать',
      'tagline': 'Покупайте • Продавайте • Находите рядом',
      'search': 'Что вы ищете?',
      'categories': 'Категории',
      'electronics': 'Электроника',
      'home': 'Дом и сад',
      'clothing': 'Одежда',
      'transport': 'Транспорт',
      'other': 'Другое',
      'latest': 'Новые объявления',
      'empty': 'Объявлений пока нет. Разместите первое!',
      'addListing': 'Добавить объявление',
    },
    'uz': {
      'language': 'Tilni tanlash',
      'welcome': 'Salom! Xush kelibsiz',
      'tagline': 'Sotib oling • Soting • Yaqindan toping',
      'search': 'Nimani qidiryapsiz?',
      'categories': 'Kategoriyalar',
      'electronics': 'Elektronika',
      'home': 'Uy va bog‘',
      'clothing': 'Kiyimlar',
      'transport': 'Transport',
      'other': 'Boshqa',
      'latest': 'Yangi e’lonlar',
      'empty': 'Hozircha e’lonlar yo‘q. Birinchi bo‘lib e’lon bering!',
      'addListing': 'E’lon qo‘shish',
    },
    'tg': {
      'language': 'Интихоби забон',
      'welcome': 'Салом! Хуш омадед',
      'tagline': 'Харед • Фурӯшед • Наздик пайдо кунед',
      'search': 'Чиро ҷустуҷӯ доред?',
      'categories': 'Категорияҳо',
      'electronics': 'Электроника',
      'home': 'Хона ва боғ',
      'clothing': 'Либос',
      'transport': 'Нақлиёт',
      'other': 'Дигар',
      'latest': 'Эълонҳои нав',
      'empty': 'Ҳоло эълон нест. Аввалин шуда эълон гузоред!',
      'addListing': 'Иловаи эълон',
    },
  };

  String text(String key) =>
      _values[locale.languageCode]?[key] ?? _values['ky']![key] ?? key;
}
