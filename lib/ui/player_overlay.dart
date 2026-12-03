import 'package:material_ui/material_ui.dart';

/// Small translucent button on the player, as in the original's menu chips.
class PlayerChip extends StatelessWidget {
  const PlayerChip({
    super.key,
    required this.label,
    required this.onPressed,
    this.tooltip,
    this.highlighted = false,
  });
  final String label;
  final VoidCallback? onPressed;
  final String? tooltip;

  /// Fills the chip with the theme colour, e.g. while Anime4K is on.
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
      side: BorderSide(color: Colors.white.withValues(alpha: .06)),
    );
    final chip = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
      child: Material(
        color: highlighted
            ? colors.primary
            : Colors.white.withValues(alpha: onPressed == null ? .04 : .08),
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: highlighted
                    ? colors.onPrimary
                    : Colors.white.withValues(
                        alpha: onPressed == null ? .4 : .88,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
    return tooltip == null ? chip : Tooltip(message: tooltip, child: chip);
  }
}

/// The list that slides in from the right edge of the player for speed,
/// quality and Anime4K choices.
class PlayerSidePanel extends StatelessWidget {
  const PlayerSidePanel({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
    this.width = 156,
  });
  final List<String> options;
  final int? selected;
  final ValueChanged<int> onSelected;
  final double width;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      width: width,
      height: double.infinity,
      child: ColoredBox(
        color: Colors.black.withValues(alpha: .72),
        child: ListView.builder(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
          itemCount: options.length,
          itemBuilder: (_, i) {
            final chosen = i == selected;
            return Material(
              color: chosen ? colors.secondaryContainer : Colors.transparent,
              child: InkWell(
                onTap: () => onSelected(i),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 11,
                  ),
                  child: Text(
                    options[i],
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 16,
                      color: chosen
                          ? colors.onSecondaryContainer
                          : Colors.white,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// What a swipe on the player is changing, shown in the middle.
typedef GestureState = ({
  IconData icon,
  String label,
  double percent,
  String text,
});

/// The original's glass card for volume and seek gestures.
class GestureIndicator extends StatelessWidget {
  const GestureIndicator(this.state, {super.key});
  final GestureState state;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Container(
      width: 170,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: .55),
        borderRadius: BorderRadius.circular(36),
        border: Border.all(color: Colors.white.withValues(alpha: .12)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(state.icon, color: Colors.white, size: 36),
          const SizedBox(height: 8),
          Text(
            state.label,
            style: TextStyle(
              color: Colors.white.withValues(alpha: .92),
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(100),
            child: LinearProgressIndicator(
              minHeight: 8,
              value: state.percent.clamp(0.0, 1.0),
              backgroundColor: Colors.white.withValues(alpha: .12),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            state.text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 20),
          ),
        ],
      ),
    ),
  );
}
