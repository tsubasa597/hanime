import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

/// Recent mpv warnings and errors, kept in memory only, so that playback
/// problems can be copied from the app without adb.
class MpvLog extends ChangeNotifier {
  MpvLog({this.capacity = 500});

  /// The app-wide log the players write to.
  static final instance = MpvLog();

  final int capacity;
  final _lines = Queue<String>();

  List<String> get lines => List.unmodifiable(_lines);

  void add(String level, String prefix, String text, {DateTime? at}) {
    final time = (at ?? DateTime.now()).toIso8601String().substring(11, 23);
    final line = '$time $level [$prefix] ${text.trimRight()}';
    _lines.addLast(line);
    while (_lines.length > capacity) {
      _lines.removeFirst();
    }
    // Also to logcat, for adb.
    debugPrint('mpv $line');
    _notify();
  }

  void clear() {
    _lines.clear();
    _notify();
  }

  bool _pending = false;

  /// Notifies after the current work, since lines may be added while
  /// widgets build; several lines in a row notify once.
  void _notify() {
    if (_pending) return;
    _pending = true;
    scheduleMicrotask(() {
      _pending = false;
      notifyListeners();
    });
  }
}
