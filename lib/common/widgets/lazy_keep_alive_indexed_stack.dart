import 'package:flutter/widgets.dart';

/// Keeps pages alive after their first visit without eagerly building every
/// bottom-navigation page on application startup.
class LazyKeepAliveIndexedStack extends StatefulWidget {
  const LazyKeepAliveIndexedStack({
    super.key,
    required this.index,
    required this.children,
    this.persistentKeys = const <Object>{},
  });

  final int index;
  final List<Widget> children;

  /// Only these visited children remain mounted when they are not active.
  /// Other pages retain the shell's previous unmount-on-switch behavior.
  final Set<Object> persistentKeys;

  @override
  State<LazyKeepAliveIndexedStack> createState() =>
      _LazyKeepAliveIndexedStackState();
}

class _LazyKeepAliveIndexedStackState extends State<LazyKeepAliveIndexedStack> {
  final Set<Object> _visited = <Object>{};

  Object _identityOf(Widget child, int index) {
    return child.key ?? ObjectKey(child);
  }

  @override
  void initState() {
    super.initState();
    _markVisited(widget.index);
  }

  @override
  void didUpdateWidget(covariant LazyKeepAliveIndexedStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    _markVisited(widget.index);
  }

  void _markVisited(int index) {
    if (index >= 0 && index < widget.children.length) {
      _visited.add(_identityOf(widget.children[index], index));
    }
  }

  @override
  Widget build(BuildContext context) {
    final safeIndex = widget.children.isEmpty
        ? 0
        : widget.index.clamp(0, widget.children.length - 1);
    return IndexedStack(
      index: safeIndex,
      children: [
        for (var i = 0; i < widget.children.length; i++)
          if (i == safeIndex ||
              (widget.persistentKeys.contains(
                    _identityOf(widget.children[i], i),
                  ) &&
                  _visited.contains(_identityOf(widget.children[i], i))))
            widget.children[i]
          else
            SizedBox.shrink(
              key: ValueKey('lazy-unvisited-$i'),
            ),
      ],
    );
  }
}
