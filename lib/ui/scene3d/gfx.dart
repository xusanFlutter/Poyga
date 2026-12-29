import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_scene/scene.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vector_math/vector_math.dart' as vm;

import '../../core/track.dart';
import 'mesh_builder.dart';
import 'textures.dart';

/// Grafika darajalari. Eng yengili har qanday 3D qurilmada ishlaydi:
/// yorug'lik oldindan hisoblanadi, effektlar yo'q.
enum GfxQuality {
  yengil('Yengil', 1.5, 0),
  orta("O'rta", 1.5, 256),
  yuqori('Yuqori', 2, 512),
  maksimal('Maksimal', 2, 1024);

  const GfxQuality(this.title, this.pixelRatio, this.textureSize);
  final String title;
  final double pixelRatio;
  final int textureSize;

  /// Yorug'lik oldindan ranglarga singdiriladi.
  bool get baked => this == yengil;
  bool operator >=(GfxQuality o) => index >= o.index;
}

/// Aqlli kattalashtirish: sahna kamroq pikselda chiziladi, keyin
/// `shaders/tiniq.frag` qirralarni tekislab, detalni tiniqlashtiradi.
enum Upscale {
  ochiq("O'chiq", 1, 0),
  sifat('Sifat', 0.85, 0.5),
  tezlik('Tezlik', 0.67, 0.8);

  const Upscale(this.title, this.scale, this.sharpness);
  final String title;
  final double scale, sharpness;
}

/// Lakli kuzov: alohida shader, shuning uchun bir marta e'lon qilinadi.
final _carPaint = FmatMaterial.define(PhysicallyBasedMaterial.source,
    features: const {PhysicallyBasedFeature.clearcoat});

/// Sahnalar ishlatadigan yorug'lik turlari. Build shunga qarab ortiqcha hisobni
/// shaderlardan olib tashlaydi: tasvir o'zgarmaydi, kadr tezlashadi. Yangi tur
/// (masalan, chiroq soyasi) qo'shilsa, shu ro'yxatga ham yozilishi kerak.
final _lighting = SceneFeatures.define(const {
  SceneFeature.shadows,
  SceneFeature.ambientOcclusion,
  SceneFeature.punctualLights,
});

/// Grafika sozlamasi va u bilan bog'liq umumiy resurslar.
abstract final class Gfx {
  static const _key = 'grafika', _upscaleKey = 'kattalashtirish';

  static GfxQuality get _default =>
      Platform.isMacOS || Platform.isWindows || Platform.isLinux
          ? (Platform.isMacOS ? GfxQuality.maksimal : GfxQuality.yuqori)
          : (Platform.isIOS ? GfxQuality.yuqori : GfxQuality.orta);

  static GfxQuality quality = _default;
  static Upscale upscale = Upscale.sifat;
  static ui.FragmentProgram? _sharpen;

  static void load(SharedPreferences prefs) {
    final saved = prefs.getString(_key);
    quality = GfxQuality.values
            .where((q) => q.name == saved)
            .firstOrNull ??
        _default;
    final up = prefs.getString(_upscaleKey);
    upscale = Upscale.values.where((u) => u.name == up).firstOrNull ??
        Upscale.sifat;
  }

  static Future<void> saveUpscale(Upscale u) async {
    upscale = u;
    (await SharedPreferences.getInstance()).setString(_upscaleKey, u.name);
  }

  /// Kattalashtirilgan tasvirni tiklovchi filtr; [step] — chizilgan bitta
  /// piksel ekranda necha pikselni egallashi. Kerak bo'lmasa `null`.
  static ui.ImageFilter? sharpenFilter(double step) {
    final program = _sharpen;
    if (program == null || upscale.sharpness == 0) return null;
    // 0 va 1-qiymatlar (o'lcham) ni dvigatel o'zi to'ldiradi.
    final shader = program.fragmentShader()
      ..setFloat(2, step)
      ..setFloat(3, upscale.sharpness);
    return ui.ImageFilter.shader(shader);
  }

  static Future<void> save(GfxQuality q) async {
    quality = q;
    (await SharedPreferences.getInstance()).setString(_key, q.name);
  }

  static final _textures = <int, Future<Map<Finish, TextureData>>>{};
  static final _materials = <(GfxQuality, Finish), Material>{};
  static Map<Finish, TextureData> _data = const {};
  static PhysicallyBasedMaterial? _water;
  static Texture2D? _puff;

  static Texture2D get puff =>
      _puff ??= Texture2D.fromPixels(generatePuff(64), 64, 64,
          sampling: const TextureSampling());

  /// Teksturalarni tayyorlaydi; sahna qurishdan oldin chaqiriladi.
  static Future<void> prepare() async {
    if (_sharpen == null && ui.ImageFilter.isShaderFilterSupported) {
      try {
        _sharpen = await ui.FragmentProgram.fromAsset('shaders/tiniq.frag');
      } catch (_) {
        // Shadersiz ham ishlaydi: tasvir oddiy cho'ziladi.
      }
    }
    final size = quality.textureSize;
    if (size == 0) return;
    _data = await (_textures[size] ??=
        Isolate.run(() => generateTextures(size)));
  }

  static Material surface(Finish f) => _materials[(quality, f)] ??= () {
        if (quality.baked) return UnlitMaterial();
        final (rough, metal, bump) = switch (f) {
          Finish.plain || Finish.tuft => (0.75, 0.0, 0.0),
          Finish.asphalt => (1.0, 1.0, 0.8),
          Finish.grass => (1.0, 0.0, 0.9),
          Finish.rock => (0.95, 0.0, 0.6),
          Finish.water => (0.06, 0.0, 0.35),
          Finish.foliage => (0.9, 0.0, 0.8),
        };
        final m = PhysicallyBasedMaterial()
          ..roughnessFactor = rough
          ..metallicFactor = metal;
        final t = _data[f];
        if (t == null) return m;
        m
          ..baseColorTexture = Texture2D.fromPixels(t.color, t.size, t.size)
          ..normalTexture = Texture2D.fromPixels(t.normal, t.size, t.size,
              content: TextureContent.data)
          ..normalScale = bump;
        if (t.roughness case final r?) {
          m.metallicRoughnessTexture = Texture2D.fromPixels(
              r, t.size, t.size, content: TextureContent.data);
        }
        if (f == Finish.water) _water = m;
        return m;
      }();

  /// Suv to'lqinlari siljib turadi.
  static void tick(double seconds) {
    _water?.normalTextureTransform = TextureTransform(
        offset: vm.Vector2(seconds * 0.021, seconds * 0.013));
  }

  static Material paint() => quality.baked
      ? UnlitMaterial()
      : (PhysicallyBasedMaterial(definition: _carPaint)
        ..roughnessFactor = 0.42
        ..metallicFactor = 0.35
        ..clearcoat = 1
        ..clearcoatRoughness = 0.05);

  /// Oyna: qoraytirilgan, ichidagi salon ko'rinib turadi.
  static Material glass() => quality.baked
      ? UnlitMaterial()
      : (PhysicallyBasedMaterial()
        ..roughnessFactor = 0.04
        ..metallicFactor = 0
        ..alphaMode = AlphaMode.blend
        ..baseColorFactor = vm.Vector4(1, 1, 1, 0.58));

  static Material matte(double roughness, [double metal = 0]) => quality.baked
      ? UnlitMaterial()
      : (PhysicallyBasedMaterial()
        ..roughnessFactor = roughness
        ..metallicFactor = metal);

  static UnlitMaterial glow({bool blend = false, double strength = 1}) {
    final m = UnlitMaterial();
    if (blend) {
      m
        ..alphaMode = AlphaMode.blend
        ..doubleSided = true;
    }
    // 1 dan yorqin rang bloom bilan haqiqiy nur sochadi.
    if (strength != 1 && !quality.baked) {
      m.baseColorFactor = vm.Vector4(strength, strength, strength, 1);
    }
    return m;
  }

  /// Quyosh (tunda oy) nuri yo'nalishi.
  static vm.Vector3 sunDirection(TrackTheme t) => switch (t) {
        TrackTheme.steppe => vm.Vector3(0.62, -0.42, 0.55),
        TrackTheme.mountain => vm.Vector3(0.55, -0.62, 0.5),
        TrackTheme.night => vm.Vector3(0.55, -0.75, 0.5),
      };

  /// Sahnaning yorug'ligi, osmoni va ekran effektlari.
  static void light(Scene scene, TrackTheme theme) {
    final q = quality, night = theme == TrackTheme.night;
    final dir = sunDirection(theme);
    if (q.baked) {
      scene
        ..toneMapping = ToneMappingMode.linear
        ..directionalLight = null;
      return;
    }
    final golden = theme == TrackTheme.steppe;
    scene
      ..features = _lighting
      ..toneMapping = ToneMappingMode.aces
      ..exposure = night ? 1.25 : 0.92
      ..directionalLight = DirectionalLight(
        direction: dir,
        color: night
            ? vm.Vector3(0.52, 0.64, 1)
            : golden
                ? vm.Vector3(1, 0.80, 0.56)
                : vm.Vector3(1, 0.93, 0.80),
        intensity: night ? 1.3 : 4.2,
        castsShadow: true,
        shadowCascadeCount: q >= GfxQuality.yuqori ? 3 : 2,
        shadowMaxDistance: q >= GfxQuality.yuqori ? 160 : 90,
        shadowMapResolution: q >= GfxQuality.maksimal ? 2048 : 1024,
        shadowSoftness: 0.06,
        contactShadows: q >= GfxQuality.maksimal,
        // Yo'l ustidan bulut soyalari suzib o'tadi.
        cloudShadowStrength: night ? 0 : 0.35,
        cloudShadowScale: 0.012,
        cloudShadowCoverage: 0.45,
      );
    if (night) {
      scene
        ..skyEnvironment = SkyEnvironment(GradientSkySource(
          zenithColor: vm.Vector3(0.012, 0.018, 0.06),
          horizonColor: vm.Vector3(0.14, 0.08, 0.24),
          groundColor: vm.Vector3(0.02, 0.02, 0.05),
          sunDirection: -dir,
          sunColor: vm.Vector3(0.5, 0.6, 0.9),
        ))
        ..environmentIntensity = 2.4;
    } else {
      final sky = GradientSkySource(
        zenithColor: golden
            ? vm.Vector3(0.10, 0.24, 0.52)
            : vm.Vector3(0.045, 0.17, 0.52),
        horizonColor: golden
            ? vm.Vector3(0.92, 0.58, 0.30)
            : vm.Vector3(0.42, 0.62, 0.84),
        groundColor: golden
            ? vm.Vector3(0.30, 0.21, 0.11)
            : vm.Vector3(0.13, 0.19, 0.09),
        sunDirection: -dir,
        sunColor: golden ? vm.Vector3(9, 5.6, 2.8) : vm.Vector3(9, 7.8, 5.8),
        sunSharpness: 900,
      );
      scene
        ..skybox = Skybox(sky)
        ..skyEnvironment = SkyEnvironment(sky)
        ..environmentIntensity = golden ? 1.0 : 1.15;
    }
    scene.fog
      ..enabled = true
      ..mode = FogMode.exponential
      ..color = night
          ? vm.Vector3(0.05, 0.035, 0.11)
          : golden
              ? vm.Vector3(0.70, 0.46, 0.26)
              : vm.Vector3(0.36, 0.53, 0.74)
      ..density = night ? 0.0022 : 0.00065
      ..maxOpacity = 0.7
      // Uzoqdagi tog' va bulutlarning o'z tusi bor, ularga tegilmaydi.
      ..cutoffDistance = night ? 0 : 820
      ..sunInScatter = night ? 0 : 0.12;
    final post = scene.postProcess;
    post.bloom
      ..enabled = true
      ..threshold = night ? 0.85 : 1.15
      ..intensity = night ? 0.30 : 0.14
      ..scatter = 0.72;
    post.bloom.lensFlare
      ..enabled = q >= GfxQuality.maksimal && !night
      ..intensity = 0.25
      ..haloIntensity = 0.3;
    post.colorGrading
      ..enabled = true
      ..contrast = 1.12
      ..saturation = 1.18
      ..temperature = golden ? 0.06 : 0;
    post.vignette
      ..enabled = true
      ..intensity = 0.24;
    post.dither = true;
    scene.ambientOcclusion
      ..enabled = q >= GfxQuality.yuqori
      ..method = AmbientOcclusionMethod.groundTruth
      ..radius = 0.9
      ..intensity = 1.1
      ..halfResolution = true;
    scene.screenSpaceReflections
      ..enabled = q >= GfxQuality.maksimal
      ..intensity = 0.9
      ..maxDistance = 60
      ..resolutionScale = 0.5;
    // Qurilma ulgurmasa, dvigatel piksel va effektlarni o'zi kamaytiradi.
    scene.renderQuality
      ..adaptive = true
      ..targetFrameRate = 60
      ..minRenderScale = 0.6;
  }
}

/// Dunyo koordinatasida zarracha chiqaruvchi manba: har zarracha navbatdagi
/// [add] qilingan nuqtadan tug'iladi.
class WorldPuffs extends EmitterShape {
  final _queue = <Float64List>[];
  int _next = 0;
  static final _rnd = math.Random();

  void add(vm.Vector3 at, vm.Vector3 dir, double spread) {
    if (_queue.length > 64) return;
    double r() => (_rnd.nextDouble() - 0.5) * spread;
    _queue.add(Float64List.fromList([
      at.x + r() * 0.4, at.y, at.z + r() * 0.4, //
      dir.x + r(), dir.y + r().abs(), dir.z + r(),
    ]));
  }

  int get waiting => _queue.length;

  void clear() {
    _queue.clear();
    _next = 0;
  }

  @override
  void sample(ParticleStorage s, int i) {
    if (_queue.isEmpty) {
      s.posY[i] = -1000;
      return;
    }
    final p = _queue[_next++ % _queue.length];
    s
      ..posX[i] = p[0]
      ..posY[i] = p[1]
      ..posZ[i] = p[2]
      ..velX[i] = p[3]
      ..velY[i] = p[4]
      ..velZ[i] = p[5];
  }
}
