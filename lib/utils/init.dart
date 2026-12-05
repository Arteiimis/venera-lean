import 'dart:async';

import 'package:flutter/foundation.dart';

abstract mixin class Init {
  bool _isInit = false;
  Future<void>? _initializing;

  Future<void> ensureInit() {
    if (_isInit) return Future.value();
    return _initializing ??= _initialize();
  }

  Future<void> _initialize() async {
    try {
      await doInit();
      _isInit = true;
    } catch (_) {
      _initializing = null;
      rethrow;
    }
  }

  @protected
  Future<void> doInit();

  Future<void> init() => ensureInit();
}
