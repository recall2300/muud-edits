import 'package:flutter/material.dart';

/// 편집기 팔레트. 다크 단일 테마로 시작한다(영상 편집은 색 판단이 중요하므로
/// UI의 채도/명도를 낮게 유지하고, 미리보기 캔버스만 중립 회색을 쓴다).
///
/// 이 클래스는 **원시 색상**만 담는다. 위젯은 아래의 시맨틱 토큰
/// ([EditorText], [EditorSurfaces], [EditorSpacing] …)을 읽고, 색을 직접
/// 만들지 않는다. Astryx 의 "토큰 → 컴포넌트" 2계층 규칙과 같다.
class EditorPalette {
  const EditorPalette._();

  /// 순수 블랙 캔버스. 영상 편집기에서 화면 바탕은 영상과 경쟁하면 안 된다.
  /// (Meta Edits 는 상단 바·타임라인·시트까지 모두 블랙 위에 얹는다.)
  static const Color background = Color(0xFF000000);

  /// 패널·시트 바닥. 블랙과 구분되되 색기를 갖지 않는 중립 다크 그레이.
  static const Color surface = Color(0xFF121214);

  /// 패널 안에서 한 단계 올라간 면(입력칸·칩·툴바 버튼).
  static const Color surfaceHigh = Color(0xFF1C1C1F);

  /// 시트·메뉴(가장 위).
  static const Color surfaceRaised = Color(0xFF262629);

  static const Color outline = Color(0xFF2E2E33);
  static const Color outlineStrong = Color(0xFF3D3D44);

  /// 유일한 포인트 컬러. 블랙 위에서 채도가 낮게 읽히는 파랑.
  static const Color accent = Color(0xFF4E8CFF);
  static const Color accentSoft = Color(0xFF1B2942);

  static const Color text = Color(0xFFF7F7F8);

  /// 본문 보조 텍스트. 예전 `textMuted` 를 그대로 두면 화면 전체가 흐린
  /// 회색이 되므로, 읽어야 하는 보조 정보는 [textSecondary] 를 쓴다.
  static const Color textSecondary = Color(0xFFD2D4DA);

  /// 정말 곁다리인 정보(타임코드·단위·개수)에만 쓰는 3차 텍스트.
  static const Color textMuted = Color(0xFF9AA0AA);

  /// 1px 경계는 색이 아니라 "빛"이다. 패널을 나누는 선은 8% 흰색.
  static const Color hairline = Color(0x14FFFFFF);

  /// 아주 옅은 표면 하이라이트(칩·버튼의 resting 배경).
  static const Color veil = Color(0x0AFFFFFF);

  /// 영상 위에 얹는 스크림·오버레이.
  static const Color scrim = Color(0xB3000000);

  /// 재생 헤드 — Edits 처럼 흰 선.
  static const Color playhead = Color(0xFFFFFFFF);

  static const Color videoTrack = Color(0xFF6E82A0);
  static const Color audioTrack = Color(0xFF23A97F);
  static const Color overlayTrack = Color(0xFF8A6BFF);
  static const Color subtitleTrack = Color(0xFFE8B33A);

  /// 클립 종류별 블록 색.
  static Color forClipKind(String kind) {
    switch (kind) {
      case 'video':
        return videoTrack;
      case 'audio':
        return audioTrack;
      case 'image':
        return const Color(0xFF4B8BFF);
      case 'text':
        return overlayTrack;
      default:
        return surfaceHigh;
    }
  }

  /// 트랙 종류별 헤더 색.
  static Color forTrackKind(String kind) {
    switch (kind) {
      case 'video':
        return videoTrack;
      case 'audio':
        return audioTrack;
      case 'overlay':
        return overlayTrack;
      default:
        return outline;
    }
  }
}

// -----------------------------------------------------------------------------
// 시맨틱 토큰 (Astryx 이식)
// -----------------------------------------------------------------------------

/// 간격 스케일 — 4px 기반. 조밀한 곳([xs]·[sm])과 넉넉한 곳([xl]·[xxl])의
/// 대비를 일부러 크게 두어 "빽빽한 표"가 아니라 "정돈된 패널"로 읽히게 한다.
abstract final class EditorSpacing {
  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;

  /// 섹션 내용이 맞춰지는 단일 기준선(content line).
  /// 제목·본문·구분선이 모두 이 값에서 시작한다.
  static const double contentLine = lg;

  static const EdgeInsets panelPadding = EdgeInsets.fromLTRB(
    contentLine,
    md,
    contentLine,
    md,
  );

  static const EdgeInsets sectionPadding = EdgeInsets.fromLTRB(
    contentLine,
    lg,
    contentLine,
    0,
  );
}

/// 모서리 반경. 컨테이너 중첩을 줄였으므로 큰 반경은 시트/캔버스에만 쓴다.
abstract final class EditorRadius {
  static const double sm = 6;
  static const double md = 10;
  static const double lg = 14;
  static const double xl = 20;
  static const double pill = 999;

  /// 타임라인 클립 모서리(Edits 의 둥근 클립).
  static const double clip = 8;

  static const BorderRadius smAll = BorderRadius.all(Radius.circular(sm));
  static const BorderRadius mdAll = BorderRadius.all(Radius.circular(md));
  static const BorderRadius lgAll = BorderRadius.all(Radius.circular(lg));
  static const BorderRadius xlAll = BorderRadius.all(Radius.circular(xl));
  static const BorderRadius clipAll = BorderRadius.all(Radius.circular(clip));
  static const BorderRadius pillAll = BorderRadius.all(Radius.circular(pill));
  static const BorderRadius lgTop = BorderRadius.vertical(
    top: Radius.circular(lg),
  );
  static const BorderRadius xlTop = BorderRadius.vertical(
    top: Radius.circular(xl),
  );
}

/// 1px 경계. 카드 중첩 대신 이 선 하나로 영역을 나눈다.
abstract final class EditorStroke {
  static const double hairline = 1;
}

/// 텍스트 위계 — **크기를 줄이는 대신 무게와 농도로** 구분한다.
/// (Astryx: "흐린 작은 회색 글씨 남발 금지")
abstract final class EditorText {
  static const Color primary = EditorPalette.text;
  static const Color secondary = EditorPalette.textSecondary;
  static const Color tertiary = EditorPalette.textMuted;
  static const Color onAccent = Colors.white;

  /// 화면/시트의 대표 제목(프로젝트 이름, 계획 제목).
  static const TextStyle display = TextStyle(
    color: primary,
    fontSize: 17,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.3,
    height: 1.25,
  );

  /// 상단 바·영역의 lead.
  static const TextStyle lead = TextStyle(
    color: primary,
    fontSize: 15,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.2,
    height: 1.25,
  );

  /// 상단 바의 프로젝트 이름(한 줄, 말줄임).
  static const TextStyle title = TextStyle(
    color: primary,
    fontSize: 14.5,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.2,
    height: 1.2,
  );

  /// 패널 안 섹션 제목.
  static const TextStyle section = TextStyle(
    color: primary,
    fontSize: 12,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.1,
    height: 1.3,
  );

  /// 본문.
  static const TextStyle body = TextStyle(
    color: secondary,
    fontSize: 13,
    fontWeight: FontWeight.w400,
    height: 1.45,
  );

  /// 강조가 필요한 본문(값·이름).
  static const TextStyle bodyStrong = TextStyle(
    color: primary,
    fontSize: 13,
    fontWeight: FontWeight.w600,
    height: 1.35,
  );

  /// 필드 라벨.
  static const TextStyle label = TextStyle(
    color: secondary,
    fontSize: 11,
    fontWeight: FontWeight.w600,
    height: 1.35,
  );

  /// 곁다리 메타데이터(단위·개수·경로).
  static const TextStyle caption = TextStyle(
    color: tertiary,
    fontSize: 11,
    fontWeight: FontWeight.w400,
    height: 1.4,
  );

  /// 타임코드·숫자(자리 고정).
  static const TextStyle numeric = TextStyle(
    color: secondary,
    fontSize: 11,
    fontWeight: FontWeight.w500,
    fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
    height: 1.3,
  );

  /// 타임라인 눈금처럼 아주 작은 숫자(그리기 전용).
  static const TextStyle tick = TextStyle(
    color: tertiary,
    fontSize: 9,
    fontWeight: FontWeight.w500,
    fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
    height: 1.1,
  );

  /// 내보내기 명령 같은 고정폭 텍스트.
  static const TextStyle mono = TextStyle(
    fontFamily: 'monospace',
    color: secondary,
    fontSize: 11,
    height: 1.45,
  );
}

/// 표면 계층 — 위로 갈수록 밝다. 3단계를 넘기지 않는다.
abstract final class EditorSurfaces {
  /// 타임라인 캔버스·미리보기 바탕.
  static const Color canvas = EditorPalette.background;

  /// 패널·시트.
  static const Color panel = EditorPalette.surface;

  /// 입력칸·호버 등 패널 안에서 한 단계 올라간 면.
  static const Color raised = EditorPalette.surfaceHigh;

  /// 시트·메뉴(가장 위).
  static const Color overlay = EditorPalette.surfaceRaised;

  /// 상단 바·트랜스포트. Edits 처럼 블랙에 그대로 얹는다.
  static const Color chrome = EditorPalette.background;

  /// 칩·알약(pill)의 resting 바탕.
  static const Color chip = EditorPalette.surfaceHigh;

  /// 칩이 선택됐을 때.
  static const Color chipSelected = EditorPalette.outline;

  /// 1px 경계선 — 색이 아니라 8% 흰색 빛.
  static const Color divider = EditorPalette.hairline;

  /// 선명한 중립 회색(핸들·구분선·비활성 트랙).
  static const Color outline = EditorPalette.outline;

  /// 아주 옅은 표면 하이라이트.
  static const Color veil = EditorPalette.veil;

  /// 영상 위 스크림.
  static const Color scrim = EditorPalette.scrim;

  static const Color accent = EditorPalette.accent;
  static const Color accentSoft = EditorPalette.accentSoft;
  static const Color danger = Color(0xFFFF4D5E);
  static const Color success = EditorPalette.audioTrack;
}

/// 반응형 계약. 코드의 분기와 주석이 같은 값을 쓰도록 여기 한 곳에 둔다.
///
/// * `>= 1024px` — wide: 상단 바 / [미리보기 | 리사이즈 가능 인스펙터] / 타임라인
/// * `768 ~ 1023px` — medium: 2영역. 클립을 선택했을 때만 좁은(축소 폭) 인스펙터
/// * `< 768px` — compact: 인스펙터 사이드 패널 없음 → 하단 BottomSheet 로 스왑
abstract final class EditorBreakpoints {
  static const double compact = 768;
  static const double wide = 1024;

  static EditorLayoutMode layoutModeFor(double width) {
    if (width >= wide) {
      return EditorLayoutMode.wide;
    }
    if (width >= compact) {
      return EditorLayoutMode.medium;
    }
    return EditorLayoutMode.compact;
  }
}

enum EditorLayoutMode {
  /// < 768px — 터치 48dp 타깃, 하단 시트 인스펙터.
  compact,

  /// 768~1023px — 축소 폭 사이드 패널(선택 시).
  medium,

  /// >= 1024px — 고정 사이드 패널 + 리사이즈 핸들.
  wide,
}

/// 터치/포인터 밀도. 좁은 화면(터치)은 48dp 최소 타깃을 반드시 확보하고,
/// 데스크톱은 compact 밀도로 정보를 더 담는다.
class EditorDensity {
  const EditorDensity({
    required this.name,
    required this.minTarget,
    required this.controlHeight,
    required this.iconSize,
    required this.panelGap,
  });

  final String name;

  /// 눌러야 하는 요소의 최소 한 변(dp).
  final double minTarget;

  /// 슬라이더·입력칸이 앉는 행 높이.
  final double controlHeight;

  final double iconSize;

  /// 패널 요소 사이 세로 간격.
  final double panelGap;

  static const EditorDensity touch = EditorDensity(
    name: 'touch',
    minTarget: 48,
    controlHeight: 44,
    iconSize: 22,
    panelGap: 10,
  );

  static const EditorDensity compact = EditorDensity(
    name: 'compact',
    minTarget: 32,
    controlHeight: 32,
    iconSize: 18,
    panelGap: 6,
  );

  /// 모바일 트랜스포트(재생·되돌리기·전체화면) 전용 밀도.
  ///
  /// Edits 의 44px 한 줄 바에 맞춰 48dp 대신 44dp 를 최소 타깃으로 쓴다
  /// (iOS HIG 의 44pt 와 같다). 타임라인·툴바는 여전히 48dp 다.
  static const EditorDensity transport = EditorDensity(
    name: 'transport',
    minTarget: 44,
    controlHeight: 40,
    iconSize: 20,
    panelGap: 4,
  );

  /// 좁은 화면(터치)에서 48dp 타깃을 보장한다.
  static EditorDensity forWidth(double width) =>
      width < EditorBreakpoints.compact ? touch : compact;

  bool get isTouch => minTarget >= 48;
}

// -----------------------------------------------------------------------------
// 테마
// -----------------------------------------------------------------------------

ThemeData buildEditorTheme() {
  final ColorScheme scheme =
      ColorScheme.fromSeed(
        seedColor: EditorPalette.accent,
        brightness: Brightness.dark,
      ).copyWith(
        surface: EditorSurfaces.panel,
        onSurface: EditorText.primary,
        surfaceContainerHighest: EditorSurfaces.raised,
        primary: EditorSurfaces.accent,
        onPrimary: EditorText.onAccent,
        // 스위치·입력칸 테두리는 보이되, 구분선(divider)은 더 옅은 토큰을 쓴다.
        outline: EditorPalette.outlineStrong,
        outlineVariant: EditorPalette.outline,
        error: EditorSurfaces.danger,
      );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: EditorSurfaces.canvas,
    splashFactory: InkSparkle.splashFactory,
    visualDensity: VisualDensity.compact,
    textTheme: const TextTheme(
      titleMedium: EditorText.lead,
      titleSmall: EditorText.section,
      bodyMedium: EditorText.body,
      bodySmall: EditorText.caption,
      labelLarge: EditorText.label,
      labelSmall: EditorText.caption,
    ),
    dividerColor: EditorSurfaces.divider,
    dividerTheme: const DividerThemeData(
      color: EditorSurfaces.divider,
      thickness: EditorStroke.hairline,
      space: EditorStroke.hairline,
    ),
    iconTheme: const IconThemeData(
      color: EditorText.primary,
      size: 20,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        // Edits 의 primary 액션은 흰 알약 + 검정 글자다.
        backgroundColor: EditorPalette.text,
        foregroundColor: EditorPalette.background,
        disabledBackgroundColor: EditorPalette.surfaceHigh,
        disabledForegroundColor: EditorText.tertiary,
        minimumSize: const Size(0, 36),
        padding: const EdgeInsets.symmetric(horizontal: EditorSpacing.lg),
        shape: const RoundedRectangleBorder(
          borderRadius: EditorRadius.pillAll,
        ),
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: EditorText.primary,
        side: const BorderSide(
          color: EditorSurfaces.divider,
          width: EditorStroke.hairline,
        ),
        minimumSize: const Size(0, 34),
        padding: const EdgeInsets.symmetric(horizontal: EditorSpacing.md),
        shape: const RoundedRectangleBorder(
          borderRadius: EditorRadius.pillAll,
        ),
        textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: EditorText.secondary,
        minimumSize: const Size(0, 34),
        padding: const EdgeInsets.symmetric(horizontal: EditorSpacing.sm),
        shape: const RoundedRectangleBorder(
          borderRadius: EditorRadius.pillAll,
        ),
        textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: EditorText.primary,
        disabledForegroundColor: EditorText.tertiary.withValues(alpha: 0.35),
        shape: const RoundedRectangleBorder(borderRadius: EditorRadius.pillAll),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: EditorSurfaces.raised,
      hintStyle: EditorText.caption,
      labelStyle: EditorText.caption,
      floatingLabelStyle: EditorText.caption,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: EditorSpacing.md,
        vertical: 10,
      ),
      // 카드 테두리 대신 채운 면으로 입력칸을 드러낸다(포커스에서만 포인트).
      border: const OutlineInputBorder(
        borderRadius: EditorRadius.mdAll,
        borderSide: BorderSide(color: Colors.transparent, width: 0),
      ),
      enabledBorder: const OutlineInputBorder(
        borderRadius: EditorRadius.mdAll,
        borderSide: BorderSide(
          color: EditorSurfaces.veil,
          width: EditorStroke.hairline,
        ),
      ),
      focusedBorder: const OutlineInputBorder(
        borderRadius: EditorRadius.mdAll,
        borderSide: BorderSide(
          color: EditorSurfaces.accent,
          width: 1.5,
        ),
      ),
    ),
    sliderTheme: SliderThemeData(
      trackHeight: 3,
      activeTrackColor: EditorPalette.text,
      inactiveTrackColor: EditorPalette.outline,
      thumbColor: EditorPalette.text,
      overlayColor: EditorPalette.text.withValues(alpha: 0.10),
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
      valueIndicatorTextStyle: EditorText.caption,
      trackShape: const RoundedRectSliderTrackShape(),
      // 눈금 점 대신 매끈한 트랙(Edits 식).
      tickMarkShape: SliderTickMarkShape.noTickMark,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: EditorSurfaces.overlay,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(borderRadius: EditorRadius.xlAll),
      titleTextStyle: EditorText.display,
      contentTextStyle: EditorText.body,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: EditorSurfaces.overlay,
      surfaceTintColor: Colors.transparent,
      elevation: 12,
      shape: const RoundedRectangleBorder(borderRadius: EditorRadius.lgAll),
      textStyle: EditorText.body,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: EditorSurfaces.overlay,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: EditorSurfaces.overlay,
      shape: RoundedRectangleBorder(borderRadius: EditorRadius.xlTop),
      showDragHandle: false,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: EditorPalette.surfaceRaised,
      contentTextStyle: EditorText.body,
      actionTextColor: EditorPalette.text,
      shape: const RoundedRectangleBorder(borderRadius: EditorRadius.pillAll),
      behavior: SnackBarBehavior.floating,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: EditorPalette.text,
      linearTrackColor: EditorPalette.outline,
    ),
    chipTheme: ChipThemeData(
      backgroundColor: EditorSurfaces.chip,
      selectedColor: EditorPalette.text,
      side: BorderSide.none,
      shape: const RoundedRectangleBorder(
        borderRadius: EditorRadius.pillAll,
      ),
      labelStyle: EditorText.label.copyWith(fontSize: 12),
      secondaryLabelStyle: EditorText.label.copyWith(
        color: EditorPalette.background,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
      showCheckmark: false,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    ),
    tooltipTheme: const TooltipThemeData(
      decoration: BoxDecoration(
        color: EditorSurfaces.overlay,
        borderRadius: EditorRadius.smAll,
      ),
      textStyle: EditorText.caption,
      waitDuration: Duration(milliseconds: 400),
    ),
  );
}
