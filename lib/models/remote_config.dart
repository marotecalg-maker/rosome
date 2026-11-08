/// Where the active remote configuration came from.
enum RemoteConfigSource {
  /// Successfully fetched from the network this session.
  remote,

  /// Loaded from the last-known-good SharedPreferences cache.
  cache,

  /// Neither network nor cache was available; using hard-coded defaults.
  defaults,
}

/// The result of one config-load cycle.
class RemoteConfigResult {
  /// The resolved config flags (may be empty when [source] is [RemoteConfigSource.defaults]).
  final Map<String, dynamic> config;

  /// The raw JSON body used to populate [config], or null for defaults.
  final String? rawBody;

  /// Where [config] came from.
  final RemoteConfigSource source;

  const RemoteConfigResult({
    required this.config,
    this.rawBody,
    required this.source,
  });

  /// A safe fallback result with empty flags and no body.
  static const RemoteConfigResult fallback = RemoteConfigResult(
    config: {},
    source: RemoteConfigSource.defaults,
  );
}
