// Only timing and filter outcomes cross into P9 diagnostics. There is no
// way to pass a position, a sensor reading or a native message here.
enum OutingProviderEvent { requested, reused, unavailable }

typedef OutingGpsReading = ({
  int ageMs,
  bool fresh,
  bool usable,
  bool coarse,
  bool rejected,
  bool reanchored,
  bool advance,
  bool fallback,
});
