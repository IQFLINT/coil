// Four arrow buttons for steering. They fire on touch-down so a turn is never late.
import 'package:flutter/material.dart';

import '../game/engine.dart';
import 'palette.dart';

class DPad extends StatelessWidget {
  const DPad({super.key, required this.onTurn});

  final ValueChanged<Cell> onTurn;

  @override
  Widget build(BuildContext context) {
    Widget key(IconData icon, Cell dir, String label) {
      return Semantics(
        button: true,
        label: label,
        child: Listener(
          onPointerDown: (_) => onTurn(dir),
          child: Container(
            width: 76,
            height: 58,
            margin: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: Palette.board,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Palette.edge, width: 2),
            ),
            child: Icon(icon, color: Palette.cream, size: 32),
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        key(Icons.keyboard_arrow_up_rounded, const Cell(0, -1), 'Up'),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            key(Icons.keyboard_arrow_left_rounded, const Cell(-1, 0), 'Left'),
            key(Icons.keyboard_arrow_down_rounded, const Cell(0, 1), 'Down'),
            key(Icons.keyboard_arrow_right_rounded, const Cell(1, 0), 'Right'),
          ],
        ),
      ],
    );
  }
}
