/// Forwarding strategies used in controlled experiments.
enum ForwardingPolicy {
  direct,
  epidemic,
  binarySprayAndWait;

  static const initialCopies = 8;

  static ForwardingPolicy parse(Object? value) {
    return values.where((policy) => policy.name == value).firstOrNull ??
        ForwardingPolicy.direct;
  }

  /// The destination can always receive a copy. Other peers require a grant.
  int grant({required int tokens, required bool destination}) {
    if (destination) return 1;
    return switch (this) {
      direct => 0,
      epidemic => 1,
      binarySprayAndWait => tokens > 1 ? tokens ~/ 2 : 0,
    };
  }
}
