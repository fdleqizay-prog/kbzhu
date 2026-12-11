// Стили оформления приложения.
import 'package:flutter/material.dart';

class Skin {
  final String name;
  final bool dark, glass, colorValues;
  final List<Color> bg; // пусто — фон из цветовой темы (Liquid Glass)
  final Color ink, mute, err, accent, dialog;
  final List<Color> dots; // белки, жиры, углеводы, калории
  final Color cardFill, tileFill, inputFill, inputEdge, btnFill, btnText;
  final Color? cardEdge, tileEdge, btnEdge;
  final double cardEdgeW, cardR, tileR, inputR, btnR;
  final List<BoxShadow> cardShadow, tileShadow, btnShadow;
  final List<Color>? btnGrad, tileTints;
  final String? font;
  final int widget; // фон виджета на телефоне

  const Skin({
    required this.name, required this.dark, this.glass = false, this.colorValues = false,
    this.bg = const [], required this.ink, required this.mute, required this.err, required this.accent, required this.dialog,
    required this.dots, required this.cardFill, required this.tileFill, required this.inputFill, required this.inputEdge,
    required this.btnFill, required this.btnText, this.cardEdge, this.tileEdge, this.btnEdge, this.cardEdgeW = 1,
    required this.cardR, required this.tileR, required this.inputR, required this.btnR,
    this.cardShadow = const [], this.tileShadow = const [], this.btnShadow = const [],
    this.btnGrad, this.tileTints, this.font, required this.widget,
  });
}

const skins = <Skin>[
  Skin(
    name: 'Liquid Glass', dark: true, glass: true,
    ink: Color(0xFFF3F5FA), mute: Color(0x99E8EEFA), err: Color(0xFFFFB0B6), accent: Color(0xFFA98BFF), dialog: Color(0xF5242D42),
    dots: [Color(0xFF7CC4FF), Color(0xFFFFA25C), Color(0xFF6FDC7A), Color(0xFFA98BFF)],
    cardFill: Color(0x14FFFFFF), cardEdge: Color(0x2BFFFFFF), tileFill: Color(0x1FFFFFFF), tileEdge: Color(0x2BFFFFFF),
    inputFill: Color(0x1FFFFFFF), inputEdge: Color(0x2BFFFFFF),
    btnFill: Color(0x29FFFFFF), btnText: Color(0xFFF3F5FA), btnEdge: Color(0x2BFFFFFF),
    cardR: 34, tileR: 22, inputR: 20, btnR: 24, widget: 0xFF222B3E,
  ),
  Skin(
    name: 'Неон', dark: true, colorValues: true,
    bg: [Color(0xFF1A0B2E), Color(0xFF07070D), Color(0xFF07070D)],
    ink: Color(0xFFEAF6FF), mute: Color(0xFF9FB3C8), err: Color(0xFFFF7A9A), accent: Color(0xFFFF3BD4), dialog: Color(0xF50D0D18),
    dots: [Color(0xFF00E5FF), Color(0xFFFF9F1C), Color(0xFF39FF88), Color(0xFFFF3BD4)],
    cardFill: Color(0xFF0D0D18), cardEdge: Color(0xFFFF3BD4), cardShadow: [BoxShadow(color: Color(0x73FF3BD4), blurRadius: 24)],
    tileFill: Color(0xFF10101F), tileEdge: Color(0xFF2B2B4A),
    inputFill: Color(0xFF10101F), inputEdge: Color(0xFF2B2B4A),
    btnFill: Color(0x00000000), btnText: Color(0xFF00E5FF), btnEdge: Color(0xFF00E5FF),
    btnShadow: [BoxShadow(color: Color(0x7300E5FF), blurRadius: 18)],
    cardR: 28, tileR: 16, inputR: 14, btnR: 16, widget: 0xFF0D0D18,
  ),
  Skin(
    name: 'Минимал', dark: false,
    bg: [Color(0xFFF4F4F2), Color(0xFFF4F4F2)],
    ink: Color(0xFF111111), mute: Color(0xFF5E5E5E), err: Color(0xFFC62828), accent: Color(0xFF2F6FEB), dialog: Color(0xFFFFFFFF),
    dots: [Color(0xFF2F6FEB), Color(0xFFE2711D), Color(0xFF2E9E5B), Color(0xFF7A4FD6)],
    cardFill: Color(0xFFFFFFFF), cardEdge: Color(0xFFE4E4E0), tileFill: Color(0xFFF7F7F5), tileEdge: Color(0xFFECECE8),
    inputFill: Color(0xFFFFFFFF), inputEdge: Color(0xFFDADAD5),
    btnFill: Color(0xFF111111), btnText: Color(0xFFFFFFFF),
    cardR: 20, tileR: 12, inputR: 12, btnR: 12, widget: 0xFF2A2A2E,
  ),
  Skin(
    name: 'Минимал тёмный', dark: true,
    bg: [Color(0xFF0E0E10), Color(0xFF0E0E10)],
    ink: Color(0xFFF2F2F2), mute: Color(0xFFA3A3AA), err: Color(0xFFFF8A80), accent: Color(0xFF5B9BFF), dialog: Color(0xFF1C1C20),
    dots: [Color(0xFF5B9BFF), Color(0xFFFF9A4D), Color(0xFF4CC77E), Color(0xFFA985FF)],
    cardFill: Color(0xFF17171A), cardEdge: Color(0xFF2A2A2F), tileFill: Color(0xFF1F1F23), tileEdge: Color(0xFF2C2C31),
    inputFill: Color(0xFF17171A), inputEdge: Color(0xFF34343A),
    btnFill: Color(0xFFF2F2F2), btnText: Color(0xFF111111),
    cardR: 20, tileR: 12, inputR: 12, btnR: 12, widget: 0xFF17171A,
  ),
  Skin(
    name: 'Неоморфизм', dark: false,
    bg: [Color(0xFFE3E8EF), Color(0xFFE3E8EF)],
    ink: Color(0xFF2D3748), mute: Color(0xFF5F6B7D), err: Color(0xFFC53030), accent: Color(0xFF3B82F6), dialog: Color(0xFFE9EDF3),
    dots: [Color(0xFF3B82F6), Color(0xFFF97316), Color(0xFF22A55A), Color(0xFF8B5CF6)],
    cardFill: Color(0xFFE3E8EF),
    cardShadow: [
      BoxShadow(color: Color(0xFFBFC6D1), offset: Offset(12, 12), blurRadius: 28),
      BoxShadow(color: Color(0xFFFFFFFF), offset: Offset(-12, -12), blurRadius: 28),
    ],
    tileFill: Color(0xFFE3E8EF),
    tileShadow: [
      BoxShadow(color: Color(0xFFC3CAD5), offset: Offset(6, 6), blurRadius: 14),
      BoxShadow(color: Color(0xFFFFFFFF), offset: Offset(-6, -6), blurRadius: 14),
    ],
    inputFill: Color(0xFFDCE2EA), inputEdge: Color(0xFFD0D7E1),
    btnFill: Color(0xFFE3E8EF), btnText: Color(0xFF3B82F6),
    btnShadow: [
      BoxShadow(color: Color(0xFFC3CAD5), offset: Offset(6, 6), blurRadius: 14),
      BoxShadow(color: Color(0xFFFFFFFF), offset: Offset(-6, -6), blurRadius: 14),
    ],
    cardR: 32, tileR: 22, inputR: 18, btnR: 20, widget: 0xFF3A4556,
  ),
  Skin(
    name: 'Пастель', dark: false,
    bg: [Color(0xFFFFE9F0), Color(0xFFF1E8FF), Color(0xFFE3F4FF)],
    ink: Color(0xFF3A2E4D), mute: Color(0xFF6E5F82), err: Color(0xFFC2185B), accent: Color(0xFFB79CFF), dialog: Color(0xFFFFFFFF),
    dots: [Color(0xFF4A9BE8), Color(0xFFF0883E), Color(0xFF3FB66B), Color(0xFF9B6BE0)],
    cardFill: Color(0xFFFFFFFF),
    cardShadow: [BoxShadow(color: Color(0x597850A0), offset: Offset(0, 18), blurRadius: 40, spreadRadius: -18)],
    tileFill: Color(0xFFF3F0F8), tileTints: [Color(0xFFE4F1FF), Color(0xFFFFEEDD), Color(0xFFE2F7E8), Color(0xFFF0E8FF)],
    inputFill: Color(0xFFFBF9FE), inputEdge: Color(0xFFEDE6F5),
    btnFill: Color(0xFFB79CFF), btnText: Color(0xFFFFFFFF), btnGrad: [Color(0xFFFF9DBB), Color(0xFFB79CFF)],
    cardR: 34, tileR: 24, inputR: 20, btnR: 22, widget: 0xFF7B6A93,
  ),
  Skin(
    name: 'Ретро-терминал', dark: true, colorValues: true, font: 'monospace',
    bg: [Color(0xFF071007), Color(0xFF0A160A)],
    ink: Color(0xFFB8F5B0), mute: Color(0xFF79B873), err: Color(0xFFFF6B6B), accent: Color(0xFF7CFF6B), dialog: Color(0xFF050B05),
    dots: [Color(0xFF6FC3FF), Color(0xFFFFB347), Color(0xFF7CFF6B), Color(0xFFD69BFF)],
    cardFill: Color(0xFF050B05), cardEdge: Color(0xFF3FA34D), cardEdgeW: 2,
    tileFill: Color(0xFF0A160A), tileEdge: Color(0xFF2E7A38),
    inputFill: Color(0xFF050B05), inputEdge: Color(0xFF2E7A38),
    btnFill: Color(0xFF0F2A12), btnText: Color(0xFF7CFF6B), btnEdge: Color(0xFF7CFF6B),
    cardR: 4, tileR: 2, inputR: 2, btnR: 2, widget: 0xFF050B05,
  ),
];
