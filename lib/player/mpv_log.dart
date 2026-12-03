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
    notifyListeners();
  }

  void clear() {
    _lines.clear();
    notifyListeners();
  }
}
