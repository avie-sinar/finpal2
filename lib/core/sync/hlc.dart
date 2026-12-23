/// Hybrid logical clock timestamp, used to order changes across devices.
///
/// Encoded as `<wallMillis padded to 15>-<counter padded to 5>-<nodeId>` so
/// that plain string comparison matches chronological order.
class Hlc implements Comparable<Hlc> {
  const Hlc(this.wallMillis, this.counter, this.nodeId);

  factory Hlc.parse(String encoded) {
    final parts = encoded.split('-');
    if (parts.length < 3) {
      throw FormatException('Invalid HLC', encoded);
    }
    return Hlc(
      int.parse(parts[0]),
      int.parse(parts[1]),
      parts.sublist(2).join('-'),
    );
  }

  final int wallMillis;
  final int counter;
  final String nodeId;

  /// Next timestamp for a local event happening at [nowMillis].
  Hlc tick(int nowMillis) {
    if (nowMillis > wallMillis) return Hlc(nowMillis, 0, nodeId);
    return Hlc(wallMillis, counter + 1, nodeId);
  }

  /// Merges a timestamp received from another device.
  Hlc receive(Hlc remote, int nowMillis) {
    final maxWall = [
      nowMillis,
      wallMillis,
      remote.wallMillis,
    ].reduce((a, b) => a > b ? a : b);
    if (maxWall == wallMillis && maxWall == remote.wallMillis) {
      final c = counter > remote.counter ? counter : remote.counter;
      return Hlc(maxWall, c + 1, nodeId);
    }
    if (maxWall == wallMillis) return Hlc(maxWall, counter + 1, nodeId);
    if (maxWall == remote.wallMillis) {
      return Hlc(maxWall, remote.counter + 1, nodeId);
    }
    return Hlc(maxWall, 0, nodeId);
  }

  String encode() =>
      '${wallMillis.toString().padLeft(15, '0')}-'
      '${counter.toString().padLeft(5, '0')}-$nodeId';

  @override
  int compareTo(Hlc other) {
    final byWall = wallMillis.compareTo(other.wallMillis);
    if (byWall != 0) return byWall;
    final byCounter = counter.compareTo(other.counter);
    if (byCounter != 0) return byCounter;
    return nodeId.compareTo(other.nodeId);
  }

  @override
  bool operator ==(Object other) =>
      other is Hlc &&
      other.wallMillis == wallMillis &&
      other.counter == counter &&
      other.nodeId == nodeId;

  @override
  int get hashCode => Object.hash(wallMillis, counter, nodeId);

  @override
  String toString() => encode();
}
