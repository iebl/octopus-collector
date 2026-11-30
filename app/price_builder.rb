require 'date'

# Turns Octopus Germany's flat time-of-use rates (plus optional smart-charging
# dispatch windows) into the same per-15-minute point shape that Tibber's
# day-ahead prices come in, so they can be written to InfluxDB with the same
# schema as solectrus/tibber-collector.
#
# Octopus DE has no day-ahead dynamic pricing: there are just a couple of
# fixed daily timeslots (e.g. GO 00:00-05:00, STANDARD the rest of the day).
# So "today" and "tomorrow" both reuse the same rate schedule. Planned
# dispatches (Octopus Intelligent Go's smart-charging windows, which can
# start/end earlier than the flat GO window) are overlaid as VERY_CHEAP.
class PriceBuilder
  SLOT_MINUTES = 15

  Point = Struct.new(:starts_at, :amount, :level)

  def self.build(rates, dispatches, today: Date.today)
    new(rates, dispatches).build(today)
  end

  def initialize(rates, dispatches)
    @rates = rates
    @cheapest_rate_name = rates.min_by { |r| r[:cents_per_kwh] }&.fetch(:name)
    @dispatches = dispatches
  end

  def build(today)
    [today, today + 1].flat_map { |date| points_for_day(date) }
  end

  private

  def points_for_day(date)
    slots_per_day = 24 * 60 / SLOT_MINUTES
    day_start = Time.local(date.year, date.month, date.day)
    (0...slots_per_day).map { |i| point_for(day_start + (i * SLOT_MINUTES * 60)) }
  end

  def point_for(time)
    rate = rate_for(time)
    level = dispatch_at?(time) ? 'VERY_CHEAP' : base_level(rate)

    Point.new(time, (rate[:cents_per_kwh] / 100.0).round(5), level)
  end

  def rate_for(time)
    tod = time.strftime('%H:%M:%S')
    @rates.find { |rate| time_in_slot?(tod, rate[:active_from], rate[:active_to]) } || @rates.first
  end

  def time_in_slot?(tod, from, to)
    return true if from.nil? || to.nil? || from == to # 24h flat rate

    if to <= from
      tod >= from || tod < to # wraps past midnight
    else
      tod >= from && tod < to
    end
  end

  def base_level(rate)
    rate[:name] == @cheapest_rate_name ? 'CHEAP' : 'NORMAL'
  end

  def dispatch_at?(time)
    @dispatches.any? { |d| time >= d[:start] && time < d[:end] }
  end
end
