require 'minitest/autorun'
require_relative '../app/price_builder'

class PriceBuilderTest < Minitest::Test
  RATES = [
    { name: 'GO', cents_per_kwh: 12.9829, active_from: '00:00:00', active_to: '05:00:00' },
    { name: 'STANDARD', cents_per_kwh: 26.0134, active_from: '05:00:00', active_to: '00:00:00' },
  ].freeze

  def test_builds_192_points_for_today_and_tomorrow
    points = PriceBuilder.build(RATES, [], today: Date.new(2026, 11, 28))
    assert_equal 192, points.size
  end

  def test_go_window_is_cheap_and_correctly_priced
    points = PriceBuilder.build(RATES, [], today: Date.new(2026, 11, 28))
    midnight = points.find { |p| p.starts_at == Time.new(2026, 11, 28, 0, 0, 0) }
    four_45 = points.find { |p| p.starts_at == Time.new(2026, 11, 28, 4, 45, 0) }

    assert_equal 'CHEAP', midnight.level
    assert_in_delta 0.129829, midnight.amount, 0.0001
    assert_equal 'CHEAP', four_45.level
  end

  def test_standard_window_is_normal_and_correctly_priced
    points = PriceBuilder.build(RATES, [], today: Date.new(2026, 11, 28))
    five_am = points.find { |p| p.starts_at == Time.new(2026, 11, 28, 5, 0, 0) }
    eleven_pm = points.find { |p| p.starts_at == Time.new(2026, 11, 28, 23, 45, 0) }

    assert_equal 'NORMAL', five_am.level
    assert_in_delta 0.260134, five_am.amount, 0.0001
    assert_equal 'NORMAL', eleven_pm.level
  end

  def test_dispatch_window_overrides_level_to_very_cheap_without_changing_amount
    dispatches = [
      { start: Time.new(2026, 11, 28, 2, 30, 0), end: Time.new(2026, 11, 28, 4, 0, 0), delta_kwh: 4.5 },
    ]
    points = PriceBuilder.build(RATES, dispatches, today: Date.new(2026, 11, 28))

    inside = points.find { |p| p.starts_at == Time.new(2026, 11, 28, 3, 0, 0) }
    before = points.find { |p| p.starts_at == Time.new(2026, 11, 28, 2, 15, 0) }
    dispatch_end = points.find { |p| p.starts_at == Time.new(2026, 11, 28, 4, 0, 0) }
    after_go_window = points.find { |p| p.starts_at == Time.new(2026, 11, 28, 5, 0, 0) }

    assert_equal 'VERY_CHEAP', inside.level
    assert_in_delta 0.129829, inside.amount, 0.0001 # unchanged, still the GO rate
    assert_equal 'CHEAP', before.level
    assert_equal 'CHEAP', dispatch_end.level # dispatch end is exclusive, but still inside the GO window
    assert_equal 'NORMAL', after_go_window.level
  end

  def test_dispatch_can_extend_into_standard_window
    dispatches = [
      { start: Time.new(2026, 11, 28, 4, 30, 0), end: Time.new(2026, 11, 28, 5, 30, 0), delta_kwh: 1.2 },
    ]
    points = PriceBuilder.build(RATES, dispatches, today: Date.new(2026, 11, 28))

    past_go_window = points.find { |p| p.starts_at == Time.new(2026, 11, 28, 5, 15, 0) }

    assert_equal 'VERY_CHEAP', past_go_window.level
    assert_in_delta 0.260134, past_go_window.amount, 0.0001 # still priced at STANDARD
  end
end
