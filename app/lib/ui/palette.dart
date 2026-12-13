import 'package:flutter/material.dart';

import '../game/engine.dart';

class Palette {
  static const night = Color(0xFF170B1F);
  static const board = Color(0xFF2A1436);
  static const edge = Color(0xFF4A2A5C);
  static const cream = Color(0xFFFFF1DD);
  static const dim = Color(0x9EFFF1DD);
  static const saffron = Color(0xFFFFC94D);
  static const rasp = Color(0xFFF0476F);
  static const mint = Color(0xFF7CF2C8);
  static const lilac = Color(0xFFC4A3FF);
  static const sky = Color(0xFF6CCBFF);

  static Color power(PowerType type) {
    switch (type) {
      case PowerType.ghost:
        return lilac;
      case PowerType.slow:
        return sky;
      case PowerType.trim:
        return rasp;
      case PowerType.doublePoints:
        return saffron;
    }
  }
}

const Map<GameMode, String> modeNames = {
  GameMode.walls: 'Walls',
  GameMode.wrap: 'Wrap',
  GameMode.gauntlet: 'Gauntlet',
  GameMode.classChallenge: 'Class',
};

const Map<GameMode, String> modeNotes = {
  GameMode.walls: 'The edge of the board ends the run.',
  GameMode.wrap: 'Leave one side and come back on the other.',
  GameMode.gauntlet: 'Walls, and a new block lands every fourth berry.',
  GameMode.classChallenge: 'Two minutes. A crash costs length, never score.',
};
