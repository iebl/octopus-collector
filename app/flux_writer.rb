require 'influxdb-client'

# Writes PriceBuilder::Point objects to InfluxDB, in the exact same shape
# solectrus/tibber-collector uses: one point per interval in the configured
# measurement (default "Prices"), with float field `amount` and string field
# `level`, no tags, timestamp at SECOND precision.
class FluxWriter
  def initialize(config, logger)
    @config = config
    @logger = logger
  end

  def push(points)
    return if points.nil? || points.empty?

    write_api.write(data: points.map { |p| point_for(p) }, bucket: @config.influx_bucket, org: @config.influx_org)
    @logger.info("Wrote #{points.size} price points to InfluxDB (measurement: #{@config.influx_measurement})")
  rescue StandardError => e
    @logger.error("Failed to write to InfluxDB: #{e.message}")
  end

  private

  def point_for(point)
    InfluxDB2::Point.new(
      name: @config.influx_measurement,
      time: point.starts_at.to_i,
      fields: { amount: point.amount, level: point.level },
    )
  end

  def write_api
    @write_api ||= influx_client.create_write_api
  end

  def influx_client
    @influx_client ||=
      InfluxDB2::Client.new(
        @config.influx_url,
        @config.influx_token,
        use_ssl: @config.influx_schema == 'https',
        precision: InfluxDB2::WritePrecision::SECOND,
      )
  end
end
