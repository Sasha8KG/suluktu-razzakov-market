import 'package:flutter/material.dart';

/// Lightweight animated placeholders for the first marketplace feed load.
class ListingShimmer extends StatefulWidget {
  const ListingShimmer({super.key, this.itemCount = 4});

  final int itemCount;

  @override
  State<ListingShimmer> createState() => _ListingShimmerState();
}

class _ListingShimmerState extends State<ListingShimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    // One gentle sweep avoids a permanently ticking animation on slow networks.
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).colorScheme.surfaceContainerHighest;
    final highlight = Theme.of(context).colorScheme.surface;

    return Column(
      key: const ValueKey('listing_shimmer'),
      children: List.generate(widget.itemCount, (index) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, child) {
                  final shift = -1.5 + (_controller.value * 3);
                  return ShaderMask(
                    blendMode: BlendMode.srcATop,
                    shaderCallback: (bounds) => LinearGradient(
                      begin: Alignment(shift, 0),
                      end: Alignment(shift + 1.2, 0),
                      colors: [base, highlight, base],
                      stops: const [0.15, 0.5, 0.85],
                    ).createShader(bounds),
                    child: child,
                  );
                },
                child: Row(
                  children: [
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: base,
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            height: 13,
                            width: double.infinity,
                            decoration: BoxDecoration(
                              color: base,
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Container(
                            height: 11,
                            width: MediaQuery.sizeOf(context).width * 0.42,
                            decoration: BoxDecoration(
                              color: base,
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          const SizedBox(height: 9),
                          Container(
                            height: 10,
                            width: 92,
                            decoration: BoxDecoration(
                              color: base,
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }),
    );
  }
}
