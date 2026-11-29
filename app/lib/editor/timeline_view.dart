import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../bridge_api.dart';
import '../commands.dart';
import '../models.dart';
import '../theme.dart';

const double _gutterWidth = 112;
const double _compactRailWidth = 32;
const double _rowHeight = 44;
const double _rowGap = 6;
const double _rulerHeight = 26;
const double _subtitleLaneHeight = 26;
const double _rightPad = 28;
const double _handleWidth = 14;
const double _toolbarHeight = 30;
const double _clipRadius = 8;

/// 클립의 어느 부분을 잡았는가.
enum ClipZone {
  /// 본체(좌우 이동).
  move,

  /// 왼쪽 끝(소스 인점 트림).
  trimStart,

  /// 오른쪽 끝(소스 아웃점 트림).
  trimEnd,
}

/// 트랙 헤더에서 누를 수 있는 토글.
enum TrackToggle { mute, hide, lock }

/// 타임라인 뷰.
///
/// 직접 그리기(CustomPainter)를 쓰는 이유: 클립이 수백 개가 되어도 위젯 트리를
/// 만들지 않아 스크롤/줌이 가볍다. 히트 테스트는 [TimelineMetrics]로 계산한다.
///
/// 조작:
/// * 핀치 줌 · 줌 버튼([_ZoomBar]) · 전체 맞춤
/// * 빈 영역/눈금 드래그 → 플레이헤드 스크럽
/// * 클립 본체 드래그 → 시간 이동([Commands.moveClip])
/// * 클립 좌/우 끝 핸들 드래그 → 트림([Commands.trimClip])
/// * 좌측 거터의 음소거/숨김/잠금 아이콘 탭 → 트랙 상태
///
/// 드래그 중에는 로컬 미리보기만 바꾸고, 손을 뗄 때 커맨드를 **한 번만** 보낸다.
///
/// 재생 중 플레이헤드는 [playhead] 노티파이어만 따라 **선 하나만** 다시 그린다
/// (클립·눈금은 [RepaintBoundary]로 분리해 다시 래스터화하지 않는다).
class TimelineView extends StatefulWidget {
  const TimelineView({
    super.key,
    required this.controller,
    this.playhead,
    this.onScrubStart,
    this.onAddClip,
  });

  final EditorController controller;

  /// 재생 헤드 시각(없으면 [EditorController.playheadMs]를 한 번만 읽는다).
  final ValueListenable<int>? playhead;

  /// 사용자가 타임라인을 만지기 시작했을 때(재생 중이면 멈추게).
  final VoidCallback? onScrubStart;

  /// 비디오 트랙 오른쪽 끝의 `+` 버튼을 누를 때(미디어 추가).
  final VoidCallback? onAddClip;

  @override
  State<TimelineView> createState() => _TimelineViewState();
}

class _TimelineViewState extends State<TimelineView> {
  /// 배율(1.0 = 전체 맞춤).
  double _zoom = 1.0;

  /// 화면 왼쪽 끝의 타임라인 시각(ms).
  double _scrollMs = 0;

  TimelineMetrics? _metrics;

  _DragMode _mode = _DragMode.none;
  ClipView? _dragClip;
  String? _dragTrackId;
  int _dragStartOffsetMs = 0;
  int _dragStartSourceMs = 0;
  int _dragDeltaMs = 0;

  /// 손을 대기 시작한 정확한 좌표.
  ///
  /// 제스처 인식기는 손가락이 슬롭(약 18px)을 넘은 뒤에야 시작되므로,
  /// `onScaleStart` 의 좌표는 누른 지점이 아니다. 핸들/본체 구분과 드래그
  /// 시작점은 pointer down 좌표를 써야 정확하다.
  Offset? _pointerDownLocal;

  /// 핀치 줌 시작 시 배율.

  /// 핀치 줌 시작 시 값.
  double _zoomAtScaleStart = 1;

  @override
  void initState() {
    super.initState();
    widget.playhead?.addListener(_followPlayhead);
  }

  @override
  void didUpdateWidget(covariant TimelineView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playhead != widget.playhead) {
      oldWidget.playhead?.removeListener(_followPlayhead);
      widget.playhead?.addListener(_followPlayhead);
    }
  }

  @override
  void dispose() {
    widget.playhead?.removeListener(_followPlayhead);
    super.dispose();
  }

  /// 재생 헤드가 화면 밖으로 나가면 따라간다(재생 중 타임라인이 멈춰 보이지 않게).
  void _followPlayhead() {
    final TimelineMetrics? metrics = _metrics;
    final ValueListenable<int>? playhead = widget.playhead;
    if (metrics == null || playhead == null || !mounted) {
      return;
    }
    final double visibleMs = metrics.visibleSpanMs;
    if (visibleMs <= 0) {
      return;
    }
    final double value = playhead.value.toDouble();
    final double left = _scrollMs;
    final double right = _scrollMs + visibleMs;
    if (value >= left + visibleMs * 0.2 && value <= right - visibleMs * 0.1) {
      return;
    }
    setState(() {
      _scrollMs = (value - visibleMs * 0.1).clamp(0.0, _maxScroll(_zoom, metrics));
    });
  }

  // ------------------------------------------------------------------ 줌/스크롤

  double _maxScroll(double zoom, TimelineMetrics metrics) {
    final double span = metrics.totalSpanMs.toDouble();
    final double visible = metrics.contentWidth / (metrics.basePxPerMs * zoom);
    return math.max(0, span - visible);
  }

  void _applyZoom(double nextZoom, {double? focusDx}) {
    final TimelineMetrics? metrics = _metrics;
    if (metrics == null) {
      return;
    }
    final double zoom =
        nextZoom.clamp(TimelineMetrics.minZoom, TimelineMetrics.maxZoom).toDouble();
    final double dx = focusDx ?? (metrics.laneLeft + metrics.contentWidth / 2);
    final int focusMs = metrics.timeAt(dx);
    setState(() {
      _zoom = zoom;
      final double pxPerMs = metrics.basePxPerMs * zoom;
      final double left = focusMs - (dx - metrics.laneLeft) / pxPerMs;
      _scrollMs = left.clamp(0.0, _maxScroll(zoom, metrics)).toDouble();
    });
  }

  void _fit() {
    final TimelineMetrics? metrics = _metrics;
    if (metrics == null) {
      return;
    }
    setState(() {
      _zoom = 1.0;
      _scrollMs = 0;
    });
  }

  // ------------------------------------------------------------------ 제스처

  void _onScaleStart(ScaleStartDetails details) {
    final TimelineMetrics? metrics = _metrics;
    final EditorState? state = widget.controller.state;
    if (metrics == null || state == null) {
      return;
    }
    _zoomAtScaleStart = _zoom;
    _dragDeltaMs = 0;
    _dragDeltaPx = 0;
    _dragClip = null;
    _dragTrackId = null;
    _mode = _DragMode.none;

    final Offset local = _pointerDownLocal ?? details.localFocalPoint;
    if (local.dx < metrics.laneLeft) {
      return; // 거터: 탭으로만 처리한다.
    }
    final ({TrackView track, ClipView clip, ClipZone zone})? hit =
        metrics.hitTestClip(state, local);
    if (hit == null) {
      _mode = _DragMode.scrub;
      widget.onScrubStart?.call();
      widget.controller.setPlayhead(metrics.timeAt(local.dx));
      return;
    }
    _dragClip = hit.clip;
    _dragTrackId = hit.track.id;
    _dragStartOffsetMs = hit.clip.offsetMs;
    _dragStartSourceMs = hit.clip.startMs;
    _mode = switch (hit.zone) {
      ClipZone.trimStart => _DragMode.trimStart,
      ClipZone.trimEnd => _DragMode.trimEnd,
      ClipZone.move => _DragMode.move,
    };
    widget.onScrubStart?.call();
    widget.controller.selectClip(hit.clip.id);
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    final TimelineMetrics? metrics = _metrics;
    if (metrics == null) {
      return;
    }
    // 두 손가락: 줌(+ 이동).
    if (details.pointerCount >= 2) {
      final double zoom = (_zoomAtScaleStart * details.scale)
          .clamp(TimelineMetrics.minZoom, TimelineMetrics.maxZoom)
          .toDouble();
      final double pxPerMs = metrics.basePxPerMs * zoom;
      final int focalMs = metrics.timeAt(details.localFocalPoint.dx);
      setState(() {
        _zoom = zoom;
        final double left =
            focalMs - (details.localFocalPoint.dx - metrics.laneLeft) / pxPerMs;
        _scrollMs = left.clamp(0.0, _maxScroll(zoom, metrics)).toDouble();
      });
      return;
    }
    switch (_mode) {
      case _DragMode.scrub:
        widget.controller.setPlayhead(metrics.timeAt(details.localFocalPoint.dx));
      case _DragMode.move:
      case _DragMode.trimStart:
      case _DragMode.trimEnd:
        final ClipView? clip = _dragClip;
        if (clip == null) {
          return;
        }
        _dragDeltaPx += details.focalPointDelta.dx;
        final int deltaMs = (_dragDeltaPx / metrics.pxPerMs).round();
        if (deltaMs != _dragDeltaMs) {
          setState(() => _dragDeltaMs = deltaMs);
        }
      case _DragMode.none:
        break;
    }
  }

  double _dragDeltaPx = 0;

  void _onScaleEnd(ScaleEndDetails details) {
    final ClipView? clip = _dragClip;
    final String? trackId = _dragTrackId;
    final _DragMode mode = _mode;
    final int delta = _dragDeltaMs;
    _mode = _DragMode.none;
    _dragClip = null;
    _dragTrackId = null;
    _dragDeltaMs = 0;
    if (clip == null || trackId == null || delta == 0) {
      return;
    }
    if (mode == _DragMode.move) {
      final int at = (_dragStartOffsetMs + delta).clamp(0, 24 * 60 * 60 * 1000);
      widget.controller.apply(
        Commands.moveClip(trackId: trackId, clipId: clip.id, atMs: at),
      );
      return;
    }
    // 트림: 타임라인 이동량을 소스 시각으로 환산한다(배속 반영).
    final double speed = clip.speed <= 0 ? 1 : clip.speed;
    final int sourceDelta = (delta * speed).round();
    const int minDurationMs = 34;
    if (mode == _DragMode.trimStart) {
      final int maxStart = clip.endMs - minDurationMs;
      final int next = (clip.startMs + sourceDelta).clamp(0, math.max(0, maxStart));
      widget.controller.apply(
        Commands.trimClip(
          trackId: trackId,
          clipId: clip.id,
          startMs: next,
          offsetMs: clip.offsetMs + ((next - clip.startMs) / speed).round(),
        ),
      );
      return;
    }
    final int sourceEnd = clip.sourceDurationMs ?? clip.endMs;
    final int minEnd = clip.startMs + minDurationMs;
    final int next = (clip.endMs + sourceDelta).clamp(
      minEnd,
      math.max(minEnd, sourceEnd),
    );
    widget.controller.apply(
      Commands.trimClip(trackId: trackId, clipId: clip.id, endMs: next),
    );
  }

  void _onTapUp(TapUpDetails details) {
    final TimelineMetrics? metrics = _metrics;
    final EditorState? state = widget.controller.state;
    if (metrics == null || state == null) {
      return;
    }
    final Offset local = details.localPosition;
    // 거터 탭: 트랙 토글(음소거/숨김/잠금).
    if (local.dx < metrics.laneLeft) {
      _handleGutterTap(metrics, state, local);
      return;
    }
    // 비디오 트랙 끝의 `+`(클립 추가).
    if (_addClipRect(state, metrics).inflate(4).contains(local)) {
      widget.onAddClip?.call();
      return;
    }
    final ({TrackView track, ClipView clip, ClipZone zone})? hit =
        metrics.hitTestClip(state, local);
    widget.controller.selectClip(hit?.clip.id);
    widget.onScrubStart?.call();
    widget.controller.setPlayhead(metrics.timeAt(local.dx));
  }

  /// 비디오 트랙 끝에 그리는 `+` 버튼 사각형(그리기와 히트 테스트 공용).
  Rect _addClipRect(EditorState state, TimelineMetrics metrics) =>
      timelineAddClipRect(state, metrics);

  void _handleGutterTap(
    TimelineMetrics metrics,
    EditorState state,
    Offset local,
  ) {
    for (int index = 0; index < state.tracks.length; index++) {
      final Rect lane = metrics.laneRect(index);
      if (local.dy < lane.top || local.dy > lane.bottom) {
        continue;
      }
      final TrackView track = state.tracks[index];
      if (metrics.compact) {
        // 좌은 레일에는 ~30px 아이콘 배지만 있다. 배지를 누르면 그 트랙의
        // 작은 시트(음소거·숨김·잠금)가 올라온다 — 12px 아이콘 3개를
        // 손가락으로 맞히게 하지 않는다.
        unawaited(_openTrackSheet(track));
        return;
      }
      for (final TrackToggle toggle in TrackToggle.values) {
        if (!metrics
            .toggleRect(index, toggle)
            .inflate(2)
            .contains(local)) {
          continue;
        }
        _toggleTrack(track, toggle);
        return;
      }
      return;
    }
  }

  void _toggleTrack(TrackView track, TrackToggle toggle) {
    widget.controller.apply(
      Commands.setTrackState(
        trackId: track.id,
        muted: toggle == TrackToggle.mute ? !track.muted : null,
        hidden: toggle == TrackToggle.hide ? !track.hidden : null,
        locked: toggle == TrackToggle.lock ? !track.locked : null,
      ),
    );
  }

  /// 좌은 화면: 트랙 하나의 상태를 시트에서 바꾼다.
  ///
  /// 시트는 [EditorController] 를 직접 구독하지 않고, 열린 시점의 값을 넣고
  /// 누를 때마다 커맨드를 보낸다(상태는 부모 타임라인이 다시 그린다).
  Future<void> _openTrackSheet(TrackView track) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: EditorSurfaces.panel,
      shape: const RoundedRectangleBorder(borderRadius: EditorRadius.xlTop),
      builder: (BuildContext context) {
        Widget row({
          required IconData icon,
          required String label,
          required String hint,
          required bool value,
          required TrackToggle toggle,
        }) {
          return ListTile(
            dense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: EditorSpacing.lg,
            ),
            leading: Icon(icon, size: 18, color: EditorText.secondary),
            title: Text(label, style: EditorText.bodyStrong),
            subtitle: Text(hint, style: EditorText.caption),
            trailing: Switch(
              value: value,
              onChanged: (_) {
                _toggleTrack(track, toggle);
                Navigator.of(context).pop();
              },
            ),
          );
        }

        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  EditorSpacing.lg,
                  EditorSpacing.md,
                  EditorSpacing.lg,
                  EditorSpacing.sm,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: EditorSpacing.md),
                        decoration: const BoxDecoration(
                          color: Color(0x38FFFFFF),
                          borderRadius: EditorRadius.pillAll,
                        ),
                      ),
                    ),
                    Text(track.name, style: EditorText.display),
                    const SizedBox(height: EditorSpacing.xxs),
                    const Text(
                      '이 트랙의 소리·표시를 바꿉니다',
                      style: EditorText.caption,
                    ),
                  ],
                ),
              ),
              row(
                icon: track.muted
                    ? Icons.volume_off_rounded
                    : Icons.volume_up_rounded,
                label: '음소거',
                hint: '트랙 소리를 끕니다',
                value: track.muted,
                toggle: TrackToggle.mute,
              ),
              row(
                icon: track.hidden
                    ? Icons.visibility_off_rounded
                    : Icons.visibility_rounded,
                label: '숨김',
                hint: '프리뷰·내보내기에서 가립니다',
                value: track.hidden,
                toggle: TrackToggle.hide,
              ),
              row(
                icon: track.locked
                    ? Icons.lock_rounded
                    : Icons.lock_open_rounded,
                label: '잠금',
                hint: '클립 이동·트림을 막습니다',
                value: track.locked,
                toggle: TrackToggle.lock,
              ),
              const SizedBox(height: EditorSpacing.md),
            ],
          ),
        );
      },
    );
  }

  // -------------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final EditorState? state = widget.controller.state;
    if (state == null) {
      return const Center(
        child: Text(
          '프로젝트가 없습니다',
          style: TextStyle(color: EditorPalette.textMuted),
        ),
      );
    }

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        // 좁은(터치) 화면에서는 Edits 처럼 얇은 아이콘 레일 + 핀치 줌만 쓴다.
        final bool compact =
            constraints.maxWidth < EditorBreakpoints.compact;
        final bool touch = compact;
        final double toolbarHeight = compact
            ? 0
            : (touch ? EditorDensity.touch.minTarget : _toolbarHeight);
        final double contentHeight =
            _rulerHeight +
            state.tracks.length * (_rowHeight + _rowGap) +
            _subtitleLaneHeight +
            10;
        final double viewportHeight = math.max(
          constraints.maxHeight - toolbarHeight,
          60,
        );
        final double canvasHeight = math.max(contentHeight, viewportHeight);
        final TimelineMetrics metrics = TimelineMetrics(
          width: constraints.maxWidth,
          height: canvasHeight,
          durationMs: state.durationMs,
          trackCount: state.tracks.length,
          zoom: _zoom,
          scrollMs: _scrollMs,
          railWidth: compact ? _compactRailWidth : _gutterWidth,
          compact: compact,
        );
        _metrics = metrics;
        final ValueListenable<int> source =
            widget.playhead ?? _StaticPlayhead(widget.controller.playheadMs);

        final Widget canvas = Listener(
          onPointerDown: (PointerDownEvent event) {
            _pointerDownLocal = event.localPosition;
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: _onTapUp,
            onScaleStart: _onScaleStart,
            onScaleUpdate: _onScaleUpdate,
            onScaleEnd: _onScaleEnd,
            child: ClipRect(
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  RepaintBoundary(
                    child: CustomPaint(
                      painter: _TimelinePainter(
                        state: state,
                        metrics: metrics,
                        selectedClipId: widget.controller.selectedClipId,
                        drag: _dragPreview(state),
                      ),
                      child: const SizedBox.expand(),
                    ),
                  ),
                  CustomPaint(
                    painter: _PlayheadPainter(
                      metrics: metrics,
                      position: source,
                    ),
                    child: const SizedBox.expand(),
                  ),
                ],
              ),
            ),
          ),
        );

        return Column(
          children: <Widget>[
            if (!compact)
              _ZoomBar(
                height: toolbarHeight,
                touch: touch,
                zoom: _zoom,
                onZoomIn: () => _applyZoom(_zoom * 1.5),
                onZoomOut: () => _applyZoom(_zoom / 1.5),
                onFit: _fit,
              ),
            Expanded(
              child: contentHeight > viewportHeight
                  ? SingleChildScrollView(
                      child: SizedBox(
                        height: canvasHeight,
                        width: constraints.maxWidth,
                        child: canvas,
                      ),
                    )
                  : canvas,
            ),
          ],
        );
      },
    );
  }

  /// 드래그 중인 클립의 임시 위치/구간(그리기용).
  TimelineDragPreview? _dragPreview(EditorState state) {
    final ClipView? clip = _dragClip;
    final _DragMode mode = _mode;
    if (clip == null || mode == _DragMode.none || _dragDeltaMs == 0) {
      return null;
    }
    final double speed = clip.speed <= 0 ? 1 : clip.speed;
    switch (mode) {
      case _DragMode.move:
        return TimelineDragPreview(
          clipId: clip.id,
          offsetMs: math.max(0, _dragStartOffsetMs + _dragDeltaMs),
        );
      case _DragMode.trimStart:
        final int sourceDelta = (_dragDeltaMs * speed).round();
        final int next = (_dragStartSourceMs + sourceDelta).clamp(
          0,
          math.max(0, clip.endMs - 34),
        );
        return TimelineDragPreview(
          clipId: clip.id,
          startMs: next,
          offsetMs: clip.offsetMs + ((next - clip.startMs) / speed).round(),
          endMs: clip.endMs,
        );
      case _DragMode.trimEnd:
        final int sourceDelta = (_dragDeltaMs * speed).round();
        final int minEnd = clip.startMs + 34;
        final int sourceEnd = clip.sourceDurationMs ?? clip.endMs;
        return TimelineDragPreview(
          clipId: clip.id,
          startMs: clip.startMs,
          endMs: (clip.endMs + sourceDelta).clamp(
            minEnd,
            math.max(minEnd, sourceEnd),
          ),
        );
      case _DragMode.none:
      case _DragMode.scrub:
        return null;
    }
  }
}

enum _DragMode { none, scrub, move, trimStart, trimEnd }

/// 드래그 중 미리보기(커밋 전 화면 표시용).
@immutable
class TimelineDragPreview {
  const TimelineDragPreview({
    required this.clipId,
    this.offsetMs,
    this.startMs,
    this.endMs,
  });

  final String clipId;
  final int? offsetMs;
  final int? startMs;
  final int? endMs;
}

/// 줌 버튼 막대(작게, 타임라인 위).
class _ZoomBar extends StatelessWidget {
  const _ZoomBar({
    required this.height,
    required this.touch,
    required this.zoom,
    required this.onZoomIn,
    required this.onZoomOut,
    required this.onFit,
  });

  final double height;
  final bool touch;
  final double zoom;
  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;
  final VoidCallback onFit;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: Row(
        children: <Widget>[
          const SizedBox(width: EditorSpacing.xs),
          _MiniButton(
            icon: Icons.zoom_out,
            tooltip: '축소',
            onTap: onZoomOut,
            touch: touch,
          ),
          _MiniButton(
            icon: Icons.zoom_in,
            tooltip: '확대',
            onTap: onZoomIn,
            touch: touch,
          ),
          _MiniButton(
            icon: Icons.fit_screen_outlined,
            tooltip: '전체 맞춤',
            onTap: onFit,
            touch: touch,
          ),
          const SizedBox(width: EditorSpacing.sm),
          Text(
            '${zoom.toStringAsFixed(1)}x',
            style: EditorText.numeric.copyWith(fontSize: 10),
          ),
          const Spacer(),
          if (!touch)
            const Flexible(
              child: Text(
                '클립 드래그: 이동 · 끝 잡기: 자르기',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: EditorText.caption,
              ),
            ),
          const SizedBox(width: EditorSpacing.sm),
        ],
      ),
    );
  }
}

class _MiniButton extends StatelessWidget {
  const _MiniButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    required this.touch,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool touch;

  @override
  Widget build(BuildContext context) {
    final double target = touch
        ? EditorDensity.touch.minTarget
        : EditorDensity.compact.minTarget;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: EditorRadius.smAll,
        onTap: onTap,
        child: SizedBox(
          width: target,
          height: target,
          child: Icon(
            icon,
            size: touch ? 20 : 16,
            color: EditorText.secondary,
          ),
        ),
      ),
    );
  }
}

/// 값이 변하지 않는 재생 헤드(엔진 없이 그릴 때).
class _StaticPlayhead implements ValueListenable<int> {
  const _StaticPlayhead(this.value);

  @override
  final int value;

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}

/// 타임라인 좌표 계산(그리기와 히트 테스트가 같은 규칙을 쓰도록 한 곳에).
class TimelineMetrics {
  TimelineMetrics({
    required this.width,
    required this.height,
    required this.durationMs,
    required this.trackCount,
    double zoom = 1.0,
    double scrollMs = 0,
    this.railWidth = _gutterWidth,
    this.compact = false,
  }) : _zoom = zoom,
       contentScrollMs = scrollMs {
    final double usable = math.max(width - railWidth - _rightPad, 60);
    basePxPerMs = usable / totalSpanMs;
    pxPerMs = basePxPerMs * _zoom;
    _scrollMs = scrollMs.clamp(0.0, maxScrollMs);
  }

  static const double minZoom = 0.25;
  static const double maxZoom = 24.0;

  final double width;
  final double height;
  final int durationMs;
  final int trackCount;

  /// 왼쪽 트랙 레일 폭. Edits 스타일 좁은 화면은 48, 데스크톱은 112.
  final double railWidth;

  /// 좁은 화면 레이아웃인가(레일에 이름을 그리지 않고 토글만 둔다).
  final bool compact;

  final double _zoom;

  /// 생성 시 요청한 스크롤(클램프 전 값 보관용).
  final double contentScrollMs;

  late final double basePxPerMs;
  late final double pxPerMs;
  late double _scrollMs;

  /// 화면 왼쪽 끝의 타임라인 시각(ms).
  double get scrollMs => _scrollMs;

  /// 줌 배율.
  double get zoom => _zoom;

  /// 프로젝트 길이 + 여유분(스크롤 가능한 전체 범위).
  int get totalSpanMs => math.max(durationMs + 3000, 8000);

  double get maxScrollMs {
    final double visible = contentWidth / pxPerMs;
    return math.max(0, totalSpanMs - visible);
  }

  /// 화면에 보이는 시간 폭(ms).
  double get visibleSpanMs => contentWidth / pxPerMs;

  double get laneLeft => railWidth;

  double get contentWidth => math.max(width - railWidth - _rightPad, 60);

  double xForTime(int ms) => laneLeft + (ms - _scrollMs) * pxPerMs;

  int timeAt(double dx) {
    final double raw = _scrollMs + (dx - laneLeft) / pxPerMs;
    if (raw.isNaN || raw.isInfinite) {
      return 0;
    }
    final int limit = 24 * 60 * 60 * 1000;
    final int clamped = raw.round();
    if (clamped < 0) {
      return 0;
    }
    return clamped > limit ? limit : clamped;
  }

  double topForTrack(int index) =>
      _rulerHeight + index * (_rowHeight + _rowGap);

  double get subtitleLaneTop => topForTrack(trackCount) + _rowHeight + _rowGap;

  Rect laneRect(int index) =>
      Rect.fromLTWH(laneLeft, topForTrack(index), contentWidth, _rowHeight);

  /// 거터의 트랙 토글 아이콘 위치(그리기와 히트 테스트가 같은 값을 쓴다).
  ///
  /// 넓은 화면 전용이다. 좌은 화면은 [railBadgeRect] 를 쓴다.
  Rect toggleRect(int index, TrackToggle toggle) {
    final double top = topForTrack(index) + _rowHeight - 20;
    final double left = 26 + toggle.index * 24;
    return Rect.fromLTWH(left, top, 20, 16);
  }

  /// 좌은 레일의 트랙 배지(종류 아이콘) 사각형. 배지를 누르면 트랙 메뉴가 열린다.
  Rect railBadgeRect(int index) =>
      Rect.fromLTWH(4, topForTrack(index) + (_rowHeight - 24) / 2, 24, 24);

  /// 좌표에 있는 클립과 잡은 지점(없으면 null).
  ({TrackView track, ClipView clip, ClipZone zone})? hitTestClip(
    EditorState state,
    Offset position,
  ) {
    if (position.dx < laneLeft - 1) {
      return null;
    }
    for (int index = 0; index < state.tracks.length; index++) {
      final Rect lane = laneRect(index);
      if (position.dy < lane.top || position.dy > lane.bottom) {
        continue;
      }
      final TrackView track = state.tracks[index];
      for (final ClipView clip in track.clips) {
        final double left = xForTime(clip.offsetMs);
        final double right = xForTime(clip.endOffsetMs);
        if (position.dx >= left - 6 && position.dx <= right + 6) {
          final ClipZone zone;
          if (right - left < _handleWidth * 2.4) {
            zone = ClipZone.move;
          } else if (position.dx <= left + _handleWidth) {
            zone = ClipZone.trimStart;
          } else if (position.dx >= right - _handleWidth) {
            zone = ClipZone.trimEnd;
          } else {
            zone = ClipZone.move;
          }
          return (track: track, clip: clip, zone: zone);
        }
      }
      return null;
    }
    return null;
  }

  /// 클립 본체만(존 구분 없이) — 기존 호출 호환용.
  ({TrackView track, ClipView clip})? hitTest(
    EditorState state,
    Offset position,
  ) {
    final ({TrackView track, ClipView clip, ClipZone zone})? hit =
        hitTestClip(state, position);
    if (hit == null) {
      return null;
    }
    return (track: hit.track, clip: hit.clip);
  }

  /// 눈금 간격: 화면에서 70px 이상이 되는 최소 단위(초).
  int tickStepMs() {
    const List<int> candidates = <int>[
      100,
      250,
      500,
      1000,
      2000,
      5000,
      10000,
      15000,
      30000,
      60000,
      120000,
      300000,
    ];
    for (final int step in candidates) {
      if (step * pxPerMs >= 70) {
        return step;
      }
    }
    return 600000;
  }
}

/// 비디오 트랙 끝에 그리는 `+`(클립 추가) 버튼 자리. 그리기와 히트 테스트 공용.
Rect timelineAddClipRect(EditorState state, TimelineMetrics metrics) {
  final int index = state.tracks.indexWhere(
    (TrackView track) => track.kind == 'video' || track.kind == 'image',
  );
  if (index < 0) {
    return Rect.zero;
  }
  final Rect lane = metrics.laneRect(index);
  final int endMs = state.tracks[index].durationMs;
  final double desired = endMs > 0
      ? metrics.xForTime(endMs) + 10
      : metrics.laneLeft + 10;
  final double x = desired.clamp(metrics.laneLeft + 2, metrics.width - 30);
  return Rect.fromLTWH(x, lane.center.dy - 13, 26, 26);
}

/// 클립·눈금·자막 — 플레이헤드와 무관한 정적인 층.
class _TimelinePainter extends CustomPainter {
  _TimelinePainter({
    required this.state,
    required this.metrics,
    required this.selectedClipId,
    this.drag,
  });

  final EditorState state;
  final TimelineMetrics metrics;
  final String? selectedClipId;
  final TimelineDragPreview? drag;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint background = Paint()..color = EditorPalette.background;
    canvas.drawRect(Offset.zero & size, background);

    _paintTrackLanes(canvas);
    _paintClips(canvas);
    _paintSubtitleLane(canvas);
    _paintRuler(canvas);

    if (state.summary.clipCount == 0) {
      _paintEmptyHint(canvas);
    }
  }

  void _paintTrackLanes(Canvas canvas) {
    for (int index = 0; index < state.tracks.length; index++) {
      final TrackView track = state.tracks[index];
      final Rect lane = metrics.laneRect(index);
      // 트랙 바탕은 선이 아니라 아주 옅은 면이다(블랙 위에서 행만 읽힌다).
      canvas.drawRRect(
        RRect.fromRectAndRadius(lane, const Radius.circular(_clipRadius)),
        Paint()..color = const Color(0xFF0F0F11),
      );

      if (metrics.compact) {
        _paintRailBadge(canvas, index, track);
        continue;
      }

      final Color accent = EditorPalette.forTrackKind(track.kind);
      canvas.drawCircle(
        Offset(14, lane.top + 14),
        3.5,
        Paint()..color = accent,
      );
      _drawText(
        canvas,
        track.name,
        Offset(24, lane.top + 7),
        metrics.railWidth - 32,
        TextStyle(
          color: track.hidden ? EditorPalette.textMuted : EditorPalette.text,
          fontSize: 12,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
        ),
      );

      // 트랙 상태 토글: 음소거 · 숨김 · 잠금(넓은 화면만).
      _paintToggle(
        canvas,
        metrics.toggleRect(index, TrackToggle.mute),
        track.muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
        active: track.muted,
      );
      _paintToggle(
        canvas,
        metrics.toggleRect(index, TrackToggle.hide),
        track.hidden ? Icons.visibility_off_rounded : Icons.visibility_rounded,
        active: track.hidden,
      );
      _paintToggle(
        canvas,
        metrics.toggleRect(index, TrackToggle.lock),
        track.locked ? Icons.lock_rounded : Icons.lock_open_rounded,
        active: track.locked,
      );
    }

    _paintAddClipButton(canvas);
  }

  /// 좁은 화면 레일의 트랙 배지 — 종류 아이콘 하나(누르면 트랙 메뉴).
  ///
  /// 음소거·숨김·잠금이 켜져 있으면 아이콘을 그 상태로 바꿔 배지에서 바로
  /// 읽히게 한다(숨은 상태를 텍스트 없이도 알 수 있게).
  void _paintRailBadge(Canvas canvas, int index, TrackView track) {
    final Rect badge = metrics.railBadgeRect(index);
    final bool flagged = track.muted || track.hidden || track.locked;
    canvas.drawRRect(
      RRect.fromRectAndRadius(badge, const Radius.circular(6)),
      Paint()
        ..color = flagged
            ? EditorPalette.text.withValues(alpha: 0.10)
            : const Color(0xFF151518),
    );
    final IconData icon = track.locked
        ? Icons.lock_rounded
        : (track.hidden
              ? Icons.visibility_off_rounded
              : (track.muted
                    ? Icons.volume_off_rounded
                    : switch (track.kind) {
                        'audio' => Icons.graphic_eq_rounded,
                        'overlay' => Icons.layers_rounded,
                        _ => Icons.movie_rounded,
                      }));
    _drawGlyph(
      canvas,
      icon,
      badge.center,
      14,
      flagged
          ? EditorPalette.text
          : EditorPalette.forTrackKind(track.kind).withValues(alpha: 0.9),
    );
  }

  /// 비디오 트랙 끝의 `+` — 바로 미디어를 더할 수 있다.
  void _paintAddClipButton(Canvas canvas) {
    final Rect rect = timelineAddClipRect(state, metrics);
    if (rect.isEmpty || rect.left > metrics.width) {
      return;
    }
    canvas.drawCircle(
      rect.center,
      rect.width / 2,
      Paint()..color = const Color(0xFF1C1C1F),
    );
    canvas.drawCircle(
      rect.center,
      rect.width / 2 - 0.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = EditorPalette.text.withValues(alpha: 0.12),
    );
    final Paint plus = Paint()
      ..color = EditorPalette.text
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    final Offset center = rect.center;
    canvas.drawLine(
      Offset(center.dx - 5, center.dy),
      Offset(center.dx + 5, center.dy),
      plus,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy - 5),
      Offset(center.dx, center.dy + 5),
      plus,
    );
  }

  void _paintToggle(
    Canvas canvas,
    Rect rect,
    IconData icon, {
    required bool active,
  }) {
    if (active) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(5)),
        Paint()..color = EditorPalette.text.withValues(alpha: 0.14),
      );
    }
    _drawGlyph(
      canvas,
      icon,
      rect.center,
      13,
      active ? EditorPalette.text : EditorPalette.textMuted,
    );
  }

  /// MaterialIcons 글리프를 캔버스에 그린다(이모지 아이콘 대신).
  void _drawGlyph(
    Canvas canvas,
    IconData icon,
    Offset center,
    double size,
    Color color,
  ) {
    final TextPainter painter = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          fontSize: size,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(
      canvas,
      Offset(
        center.dx - painter.width / 2,
        center.dy - painter.height / 2,
      ),
    );
  }

  void _paintClips(Canvas canvas) {
    for (int index = 0; index < state.tracks.length; index++) {
      final TrackView track = state.tracks[index];
      final Rect lane = metrics.laneRect(index);
      for (final ClipView clip in track.clips) {
        final TimelineDragPreview? preview = drag;
        final bool dragging = preview != null && preview.clipId == clip.id;
        final int offsetMs = dragging ? (preview.offsetMs ?? clip.offsetMs) : clip.offsetMs;
        final int startMs = dragging ? (preview.startMs ?? clip.startMs) : clip.startMs;
        final int endMs = dragging ? (preview.endMs ?? clip.endMs) : clip.endMs;
        final double speed = clip.speed <= 0 ? 1 : clip.speed;
        final int durationMs = ((endMs - startMs) / speed).round();

        final double left = metrics.xForTime(offsetMs);
        final double right = metrics.xForTime(offsetMs + durationMs);
        if (right < metrics.laneLeft || left > metrics.width) {
          continue; // 화면 밖
        }
        final double visibleLeft = math.max(left, metrics.laneLeft);
        final double visibleRight = math.min(right, metrics.width);
        if (visibleRight - visibleLeft < 2) {
          continue;
        }
        final Rect rect = Rect.fromLTRB(
          visibleLeft,
          lane.top + 3,
          math.max(visibleRight, visibleLeft + 2),
          lane.bottom - 3,
        );
        final RRect rounded = RRect.fromRectAndRadius(
          rect,
          const Radius.circular(_clipRadius),
        );

        canvas.save();
        canvas.clipRRect(rounded);
        _paintClipBody(canvas, clip, rect);
        _paintEdgeScrim(canvas, rect);
        canvas.restore();

        final bool selected = clip.id == selectedClipId;
        // 선택 테두리: Edits 처럼 선명한 흰색(포인트 컬러는 조절 UI 에만).
        if (selected) {
          canvas.drawRRect(
            rounded.deflate(1),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2
              ..color = EditorPalette.text,
          );
          _paintTrimHandles(canvas, rect);
        } else if (dragging) {
          canvas.drawRRect(
            rounded.deflate(1),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.4
              ..color = EditorPalette.text.withValues(alpha: 0.65),
          );
        }

        // 클립 이름 + 길이(상단 그라디언트 위).
        if (rect.width > 28) {
          _drawText(
            canvas,
            clip.label,
            Offset(rect.left + 8, rect.top + 6),
            rect.width - 16,
            const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.1,
            ),
          );
          if (rect.height > 26 && rect.width > 74) {
            final String timecode = formatTimecode(durationMs);
            final String suffix = (speed - 1).abs() < 0.01
                ? ''
                : ' · ${speed.toStringAsFixed(2)}x';
            _drawText(
              canvas,
              '$timecode$suffix',
              Offset(rect.left + 8, rect.bottom - 16),
              rect.width - 16,
              TextStyle(
                color: Colors.white.withValues(alpha: 0.7),
                fontSize: 9,
                fontWeight: FontWeight.w500,
              ),
            );
          }
        }
      }
    }
  }

  /// 클립 몸통 — 종류마다 "어떤 재료인지"가 보이게 그린다.
  ///
  /// * 영상·사진: 필름 스트립(프레임 칸) + 상단 라벨용 그라디언트
  /// * 오디오: 웨이브폼
  /// * 텍스트: 보라색 판 + 문구 줄
  void _paintClipBody(Canvas canvas, ClipView clip, Rect rect) {
    final double strength = clip.enabled ? 1.0 : 0.42;
    switch (clip.kind) {
      case 'audio':
        _paintLayeredRect(
          canvas,
          rect,
          <Color>[
            EditorPalette.audioTrack.withValues(alpha: 0.85 * strength),
            EditorPalette.audioTrack.withValues(alpha: 0.45 * strength),
          ],
        );
        _paintWaveform(canvas, clip, rect);
      case 'text':
        _paintLayeredRect(
          canvas,
          rect,
          <Color>[
            EditorPalette.overlayTrack.withValues(alpha: 0.75 * strength),
            EditorPalette.overlayTrack.withValues(alpha: 0.38 * strength),
          ],
        );
      case 'image':
        _paintLayeredRect(
          canvas,
          rect,
          <Color>[
            const Color(0xFF2C3A55).withValues(alpha: strength),
            const Color(0xFF141A26).withValues(alpha: strength),
          ],
        );
        _paintFilmStrip(canvas, clip, rect);
      default:
        _paintLayeredRect(
          canvas,
          rect,
          <Color>[
            const Color(0xFF343941).withValues(alpha: strength),
            const Color(0xFF1A1C20).withValues(alpha: strength),
          ],
        );
        _paintFilmStrip(canvas, clip, rect);
    }
  }

  void _paintLayeredRect(Canvas canvas, Rect rect, List<Color> colors) {
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: colors,
        ).createShader(rect),
    );
  }

  /// 라벨과 길이 글씨가 프레임 칸·파형 위에서도 읽히도록 가장자리를 어둡힌다.
  void _paintEdgeScrim(Canvas canvas, Rect rect) {
    final double topBand = math.min(20, rect.height * 0.55);
    canvas.drawRect(
      Rect.fromLTWH(rect.left, rect.top, rect.width, topBand),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            Colors.black.withValues(alpha: 0.45),
            Colors.transparent,
          ],
        ).createShader(Rect.fromLTWH(rect.left, rect.top, rect.width, topBand)),
    );
    final double bottomBand = math.min(14, rect.height * 0.4);
    canvas.drawRect(
      Rect.fromLTWH(
        rect.left,
        rect.bottom - bottomBand,
        rect.width,
        bottomBand,
      ),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: <Color>[
            Colors.black.withValues(alpha: 0.42),
            Colors.transparent,
          ],
        ).createShader(
          Rect.fromLTWH(
            rect.left,
            rect.bottom - bottomBand,
            rect.width,
            bottomBand,
          ),
        ),
    );
  }

  /// 필름 스트립 — 아래쪽에 프레임 칸을 늘어놓고, 위쪽은 라벨이 읽히게 어둡힌다.
  void _paintFilmStrip(Canvas canvas, ClipView clip, Rect rect) {
    final double bandTop = rect.top + math.max(20, rect.height * 0.38);
    if (rect.bottom - bandTop < 6) {
      return;
    }
    const double cell = 18;
    int cellIndex = 0;
    for (double x = rect.left; x < rect.right - 1; x += cell) {
      final double width = math.min(cell - 3, rect.right - x - 1);
      if (width >= 3) {
        final double light = 0.07 + 0.16 * _hashUnit(clip.id, cellIndex);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x + 1.5, bandTop, width, rect.bottom - bandTop - 1.5),
            const Radius.circular(2),
          ),
          Paint()..color = Colors.white.withValues(alpha: light),
        );
      }
      cellIndex++;
    }
    canvas.drawRect(
      Rect.fromLTWH(rect.left, rect.top, rect.width, 22),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            Colors.black.withValues(alpha: 0.34),
            Colors.transparent,
          ],
        ).createShader(Rect.fromLTWH(rect.left, rect.top, rect.width, 22)),
    );
  }

  /// 오디오 클립의 웨이브폼(중앙 기준 상하 대칭 막대).
  void _paintWaveform(Canvas canvas, ClipView clip, Rect rect) {
    final double mid = rect.center.dy;
    final double maxAmplitude = math.max(3, rect.height / 2 - 6);
    final Paint bar = Paint()
      ..color = Colors.white.withValues(alpha: 0.42)
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    int index = 0;
    for (double x = rect.left + 4; x < rect.right - 2; x += 3.5) {
      final double unit = _hashUnit('${clip.id}-wave', index);
      final double amplitude = maxAmplitude * (0.16 + 0.84 * unit * unit);
      canvas.drawLine(
        Offset(x, mid - amplitude),
        Offset(x, mid + amplitude),
        bar,
      );
      index++;
    }
  }

  /// 선택된 클립 양 끝의 캡슐형 트림 핸들.
  void _paintTrimHandles(Canvas canvas, Rect rect) {
    final Paint handle = Paint()..color = EditorPalette.text;
    final double height = math.min(22, rect.height - 8);
    final double top = rect.center.dy - height / 2;
    for (final double left in <double>[rect.left + 3.5, rect.right - 9]) {
      final RRect capsule = RRect.fromRectAndRadius(
        Rect.fromLTWH(left, top, 5.5, height),
        const Radius.circular(2.75),
      );
      // 흰 선택 테두리 위에서도 핸들이 따로 보이게 얇은 어두운 테를 둘러 준다.
      canvas.drawRRect(
        capsule.inflate(0.9),
        Paint()..color = Colors.black.withValues(alpha: 0.45),
      );
      canvas.drawRRect(capsule, handle);
    }
  }

  /// id 로부터 0..1 사이의 고정된 값(매 프레임 흔들리지 않게).
  double _hashUnit(String seed, int index) {
    int hash = 0x811C9DC5;
    for (final int unit in seed.codeUnits) {
      hash = (hash ^ unit) * 0x01000193 & 0x7FFFFFFF;
    }
    hash = (hash * 1103515245 + index * 7919 + 12345) & 0x7FFFFFFF;
    return (hash % 1000) / 999;
  }

  void _paintSubtitleLane(Canvas canvas) {
    final double top = metrics.subtitleLaneTop;
    if (top + _subtitleLaneHeight > metrics.height) {
      return;
    }
    final Rect lane = Rect.fromLTWH(
      metrics.laneLeft,
      top,
      metrics.contentWidth,
      _subtitleLaneHeight,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(lane, const Radius.circular(_clipRadius)),
      Paint()..color = const Color(0xFF0B0B0D),
    );
    _drawText(
      canvas,
      '자막',
      Offset(metrics.compact ? 4 : 24, top + 7),
      metrics.railWidth - 30,
      TextStyle(
        color: EditorPalette.textMuted.withValues(alpha: 0.85),
        fontSize: metrics.compact ? 8.5 : 10,
        fontWeight: FontWeight.w500,
      ),
    );

    final Paint itemPaint = Paint()
      ..color = EditorPalette.subtitleTrack.withValues(alpha: 0.72);
    for (final SubtitleView item in state.subtitles) {
      final double left = metrics.xForTime(item.startMs);
      final double right = metrics.xForTime(item.endMs);
      if (right - left < 2 || right < metrics.laneLeft || left > metrics.width) {
        continue;
      }
      final Rect rect = Rect.fromLTRB(
        math.max(left, metrics.laneLeft),
        top + 4,
        math.min(right, metrics.width),
        top + _subtitleLaneHeight - 4,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(4)),
        itemPaint,
      );
      if (rect.width > 40) {
        _drawText(
          canvas,
          item.text,
          Offset(rect.left + 5, rect.top + 3),
          rect.width - 10,
          const TextStyle(
            color: Color(0xFF17130A),
            fontSize: 9,
            fontWeight: FontWeight.w600,
          ),
        );
      }
    }
  }

  void _paintRuler(Canvas canvas) {
    final int step = metrics.tickStepMs();
    final int first = (metrics.scrollMs / step).floor() * step;
    final int last = (metrics.scrollMs + metrics.visibleSpanMs).ceil() + step;
    final Paint major = Paint()
      ..color = EditorPalette.text.withValues(alpha: 0.22)
      ..strokeWidth = 1;
    final Paint minor = Paint()
      ..color = EditorPalette.text.withValues(alpha: 0.10)
      ..strokeWidth = 1;

    for (int ms = math.max(0, first); ms <= last; ms += step) {
      final double x = metrics.xForTime(ms);
      if (x < metrics.railWidth || x > metrics.width) {
        continue;
      }
      canvas.drawLine(
        Offset(x, _rulerHeight - 7),
        Offset(x, _rulerHeight),
        major,
      );
      // 중간 지점에 짧은 눈금을 하나 더 둡다 — 숫자 사이 간격이 읽힘다.
      final double halfX = metrics.xForTime(ms + step ~/ 2);
      if (halfX >= metrics.railWidth && halfX <= metrics.width) {
        canvas.drawLine(
          Offset(halfX, _rulerHeight - 4),
          Offset(halfX, _rulerHeight),
          minor,
        );
      }
      _drawText(
        canvas,
        _shortTime(ms),
        Offset(x + 4, 4),
        60,
        TextStyle(
          color: EditorPalette.textMuted.withValues(alpha: 0.8),
          fontSize: 9,
          fontWeight: FontWeight.w500,
        ),
      );
    }
  }

  void _paintEmptyHint(Canvas canvas) {
    _drawText(
      canvas,
      '미디어를 추가하면 여기에 클립이 표시됩니다',
      Offset(metrics.laneLeft + 44, _rulerHeight + 8),
      metrics.contentWidth - 32,
      TextStyle(
        color: EditorPalette.textMuted.withValues(alpha: 0.9),
        fontSize: 11,
      ),
    );
  }

  void _drawText(
    Canvas canvas,
    String text,
    Offset offset,
    double maxWidth,
    TextStyle style,
  ) {
    if (maxWidth <= 0) {
      return;
    }
    final TextPainter painter = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: 1,
      ellipsis: '…',
      textDirection: TextDirection.ltr,
    );
    painter.layout(maxWidth: maxWidth);
    painter.paint(canvas, offset);
  }

  String _shortTime(int ms) {
    final int totalSeconds = ms ~/ 1000;
    final int minutes = totalSeconds ~/ 60;
    final int seconds = totalSeconds % 60;
    final String mm = minutes.toString().padLeft(2, '0');
    final String ss = seconds.toString().padLeft(2, '0');
    if (ms % 1000 != 0) {
      final String msPart = (ms % 1000).toString().padLeft(3, '0');
      return '$mm:$ss.$msPart';
    }
    return '$mm:$ss';
  }

  @override
  bool shouldRepaint(covariant _TimelinePainter oldDelegate) {
    return !identical(oldDelegate.state, state) ||
        oldDelegate.selectedClipId != selectedClipId ||
        oldDelegate.drag != drag ||
        oldDelegate.metrics.pxPerMs != metrics.pxPerMs ||
        oldDelegate.metrics.railWidth != metrics.railWidth ||
        oldDelegate.metrics.compact != metrics.compact ||
        oldDelegate.metrics.scrollMs != metrics.scrollMs ||
        oldDelegate.metrics.width != metrics.width ||
        oldDelegate.metrics.height != metrics.height;
  }
}

/// 재생 헤드 선만 그리는 층. [position]이 바뀔 때 이 층만 다시 칠한다.
class _PlayheadPainter extends CustomPainter {
  _PlayheadPainter({required this.metrics, required this.position})
    : super(repaint: position);

  final TimelineMetrics metrics;
  final ValueListenable<int> position;

  @override
  void paint(Canvas canvas, Size size) {
    final double x = metrics.xForTime(position.value);
    if (x < metrics.railWidth - 1 || x > metrics.width) {
      return;
    }
    final Paint line = Paint()
      ..color = EditorPalette.playhead
      ..strokeWidth = 1.6;
    canvas.drawLine(Offset(x, 6), Offset(x, metrics.height), line);

    // 타임라인 상단의 작은 흰손잡이(스크럽 지점이 바로 보이게).
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x - 4.5, 1, 9, 10),
        const Radius.circular(3),
      ),
      Paint()..color = EditorPalette.playhead,
    );
  }

  @override
  bool shouldRepaint(covariant _PlayheadPainter oldDelegate) {
    return oldDelegate.position != position ||
        oldDelegate.metrics.pxPerMs != metrics.pxPerMs ||
        oldDelegate.metrics.railWidth != metrics.railWidth ||
        oldDelegate.metrics.compact != metrics.compact ||
        oldDelegate.metrics.scrollMs != metrics.scrollMs ||
        oldDelegate.metrics.width != metrics.width ||
        oldDelegate.metrics.height != metrics.height;
  }
}
