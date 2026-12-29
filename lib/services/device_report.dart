class DeviceReport {
  const DeviceReport(this.data);
  final Map<String, dynamic> data;
  int? get battery => data['battery'] as int?;
  String get power => battery == null
      ? 'Battery level unavailable'
      : 'Battery at $battery percent${data['charging'] == true ? ', charging' : ''}';
  String gb(String k) => ((data[k] as num) / 1e9).toStringAsFixed(1);
  String get network => data['connection'] == 'offline'
      ? 'This phone is offline'
      : 'Connected via ${data['connection']}${data['online'] == true ? '' : ', internet access unconfirmed'}';
  String describe(String part) {
    final storage = '${gb("available")} gigabytes of storage free';
    final memory = '${gb("memory")} gigabytes of memory available';
    final model =
        'I’m running on this ${data["model"]}, with Android ${data["android"]}';
    return switch (part) {
      'network' => '$network.',
      'storage' => '$storage out of ${gb("capacity")}.',
      'memory' => '$memory out of ${gb("ram")}.',
      'battery' => '$power.',
      'device' => '$model.',
      _ => '$power. $network. $storage, and $memory.'
    };
  }
}
