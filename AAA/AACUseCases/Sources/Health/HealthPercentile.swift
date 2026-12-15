/// Interpolate between adjacent ranks of measurements sorted in ascending order.
func healthPercentile(_ fraction: Double, of sorted: [Double]) -> Double? {
  guard !sorted.isEmpty, (0 ... 1).contains(fraction) else {
    return nil
  }
  let rank = fraction * Double(sorted.count - 1)
  let index = Int(rank)
  let next = sorted[min(index + 1, sorted.count - 1)]
  return sorted[index] + (next - sorted[index]) * (rank - Double(index))
}
