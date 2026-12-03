import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanime/player/anime4k.dart';
import 'package:hanime/ui/anime4k.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

class RecordingMpv extends Fake implements NativePlayer {
  final commands = <List<String>>[];

  @override
  Future<void> command(
    List<String> args, {
    bool waitForInitialization = true,
  }) async {
    commands.add(args);
  }

  // Reading back blocks the UI thread while mpv compiles the shaders.
  @override
  Future<String> getProperty(
    String name, {
    bool waitForInitialization = true,
  }) => fail('applyTo must not read mpv properties');
}

class VideoTracks extends PlatformPlayer {
  VideoTracks() : super(configuration: const PlayerConfiguration());

  @override
  Future<int> get handle async => 7;

  void resize(int width, int height) {
    final params = VideoParams(dw: width, dh: height);
    state = state.copyWith(videoParams: params);
    videoParamsController.add(params);
  }
}

class ReadyVideoOutput extends Fake implements PlatformVideoController {}

class RecordingVideoController extends Fake implements VideoController {
  RecordingVideoController(this.player);

  @override
  final Player player;
  @override
  final notifier = ValueNotifier<PlatformVideoController?>(null);
  @override
  final rect = ValueNotifier<Rect?>(null);
  @override
  final platform = Completer<PlatformVideoController>()
    ..complete(ReadyVideoOutput());
  final sizes = <(int?, int?)>[];

  @override
  Future<void> setSize({int? width, int? height}) async {
    sizes.add((width, height));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('原版的两套滤镜顺序及九个 GLSL 文件均在应用资源内', () async {
    List<String> names(Anime4kMode mode) => mode.assets
        .map((a) => a.split('Anime4K_').last.split('.').first)
        .toList();
    expect(names(Anime4kMode.performance), [
      'Clamp_Highlights',
      'Restore_CNN_M',
      'Restore_CNN_S',
      'Upscale_CNN_x2_M',
      'AutoDownscalePre_x2',
      'AutoDownscalePre_x4',
      'Upscale_CNN_x2_S',
    ]);
    expect(names(Anime4kMode.quality), [
      'Clamp_Highlights',
      'Restore_CNN_VL',
      'Upscale_CNN_x2_VL',
      'AutoDownscalePre_x2',
      'AutoDownscalePre_x4',
      'Upscale_CNN_x2_M',
    ]);
    final assets = Anime4kMode.values.expand((m) => m.assets).toSet();
    expect(assets, hasLength(9));
    for (final asset in assets) {
      expect(await rootBundle.loadString(asset), contains('//!HOOK'));
    }
  });

  test('手机只跑轻量的修复和一次放大，1080p 及以上跳过修复', () {
    List<String> names(Iterable<String> assets) =>
        assets.map((a) => a.split('Anime4K_').last.split('.').first).toList();
    expect(names(Anime4kMode.performance.mobileAssets(720)), [
      'Clamp_Highlights',
      'Restore_CNN_S',
      'Upscale_CNN_x2_S',
    ]);
    expect(names(Anime4kMode.quality.mobileAssets(0)), [
      'Clamp_Highlights',
      'Restore_CNN_M',
      'Upscale_CNN_x2_M',
    ]);
    expect(names(Anime4kMode.quality.mobileAssets(1080)), [
      'Clamp_Highlights',
      'Upscale_CNN_x2_M',
    ]);
    expect(Anime4kMode.off.mobileAssets(480), isEmpty);
  });

  test('Android 输出尺寸按整块屏幕计算，不随窗口变化', () {
    const display = Size(1080, 2400);
    const video = VideoParams(dw: 1280, dh: 720);
    expect(
      androidSurfaceSize(display, video, enabled: true),
      const Size(1920, 1080),
    );
    expect(
      androidSurfaceSize(display, video, enabled: false),
      const Size(1280, 720),
    );
    // Portrait sources fit the screen held upright.
    expect(
      androidSurfaceSize(
        display,
        const VideoParams(dw: 540, dh: 960),
        enabled: true,
      ),
      const Size(1080, 1920),
    );
    expect(
      androidSurfaceSize(display, const VideoParams(), enabled: true),
      isNull,
    );
  });

  test('mpv 整组替换着色器，支持路径分隔符，关闭时清空，缺文件时不发送', () async {
    final player = RecordingMpv();
    final separator = Platform.isWindows ? ';' : ':';
    final root = '目录$separator 示例/';
    String resolve(String uri) => root + uri.substring('asset:///'.length);
    bool present(String _) => true;
    for (final mode in [Anime4kMode.performance, Anime4kMode.quality]) {
      await mode.applyTo(
        player,
        mobile: false,
        resolveAsset: resolve,
        exists: present,
      );
      final expectedRoot = '目录\\$separator 示例/';
      expect(player.commands.last, [
        'change-list',
        'glsl-shaders',
        'set',
        mode.assets.map((a) => expectedRoot + a).join(separator),
      ]);
      await mode.applyTo(
        player,
        mobile: true,
        sourceHeight: 720,
        resolveAsset: resolve,
        exists: present,
      );
      expect(
        player.commands.last.last,
        mode.mobileAssets(720).map((a) => expectedRoot + a).join(separator),
      );
    }
    await Anime4kMode.off.applyTo(player, resolveAsset: resolve);
    expect(player.commands.last, ['change-list', 'glsl-shaders', 'clr', '']);
    final count = player.commands.length;
    await expectLater(
      Anime4kMode.quality.applyTo(
        player,
        mobile: false,
        resolveAsset: resolve,
        exists: (p) => !p.endsWith('Restore_CNN_VL.glsl'),
      ),
      throwsStateError,
    );
    await expectLater(
      Anime4kMode.performance.applyTo(
        player,
        resolveAsset: (_) => throw StateError('missing asset'),
      ),
      throwsStateError,
    );
    expect(player.commands, hasLength(count));
  });

  test('输出纹理适应实际显示像素、黑边、旋转及切换视频时的空尺寸', () {
    const video = VideoParams(dw: 640, dh: 360);
    expect(
      anime4kOutputSize(const Size(800, 600), 1, video),
      const Size(800, 450),
    );
    // Capped at twice the source: 1600 × 900 would need a second upscale.
    expect(
      anime4kOutputSize(const Size(800, 600), 2, video),
      const Size(1280, 720),
    );
    expect(
      anime4kOutputSize(const Size(350, 180), 1, video),
      const Size(320, 180),
    );
    expect(
      anime4kOutputSize(
        const Size(800, 600),
        2,
        const VideoParams(dw: 640, dh: 360, rotate: 90),
      ),
      const Size(675, 1200),
    );
    expect(
      anime4kOutputSize(const Size(800, 600), 1, const VideoParams()),
      isNull,
    );
    expect(anime4kOutputSize(Size.zero, 2, video), isNull);
  });

  testWidgets(
    '换清晰度和调整窗口后重新应用纹理尺寸，关闭增强恢复自然尺寸',
    (tester) async {
      final tracks = VideoTracks()..resize(1280, 720);
      final controller = RecordingVideoController(
        Player(platformPlayer: tracks),
      );
      final android = defaultTargetPlatform == TargetPlatform.android;
      final androidSizes = <(int?, int?)>[];
      const channel = MethodChannel('com.alexmercerind/media_kit_video');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'VideoOutputManager.SetSurfaceSize');
        final args = call.arguments as Map;
        expect(args['handle'], '7');
        final width = int.parse(args['width'] as String);
        final height = int.parse(args['height'] as String);
        androidSizes.add((width, height));
        controller.rect.value = Rect.fromLTWH(
          0,
          0,
          width.toDouble(),
          height.toDouble(),
        );
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      addTearDown(controller.rect.dispose);
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.display.size = const Size(1600, 1200);
      addTearDown(tester.view.reset);
      addTearDown(tester.view.display.reset);
      addTearDown(tracks.dispose);
      addTearDown(controller.notifier.dispose);

      Future<void> show({required double width, required bool enabled}) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              child: SizedBox(
                width: width,
                height: 450,
                child: Anime4kVideo(
                  controller,
                  enabled: enabled,
                  onSizeError: () => fail('调整纹理尺寸失败'),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }

      final sizes = android ? androidSizes : controller.sizes;
      await show(width: 600, enabled: true);
      // Android sizes for the 1600 × 1200 screen, the others for the widget.
      expect(sizes.last, android ? (1600, 900) : (1200, 675));
      sizes.clear();
      controller.rect.value = const Rect.fromLTWH(0, 0, 640, 360);
      tracks.resize(640, 360);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 100));
      expect(sizes, [
        if (!android) (null, null),
        android ? (1280, 720) : (1200, 675),
      ]);
      sizes.clear();
      await show(width: 400, enabled: true);
      // Resizing on Android rebuilds mpv's renderer, so the widget size
      // must not matter there.
      expect(sizes, android ? isEmpty : [(800, 450)]);
      await show(width: 400, enabled: false);
      expect(sizes.last, android ? (640, 360) : (null, null));
      expect(android ? controller.sizes : androidSizes, isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
      TargetPlatform.macOS,
    }),
  );
}
