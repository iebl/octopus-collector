require 'dotenv/load'

class Config
  attr_reader :octopus_email,
              :octopus_password,
              :octopus_account_number,
              :octopus_interval,
              :influx_host,
              :influx_schema,
              :influx_port,
              :influx_token,
              :influx_org,
              :influx_bucket,
              :influx_measurement

  def self.from_env
    new(ENV)
  end

  def initialize(env)
    @octopus_email = env.fetch('OCTOPUS_EMAIL')
    @octopus_password = env.fetch('OCTOPUS_PASSWORD')

    # Optional: auto-discovered on first login if left blank, same as the
    # calamari ioBroker adapter does.
    @octopus_account_number = env['OCTOPUS_ACCOUNT_NUMBER']

    @octopus_interval = env.fetch('OCTOPUS_INTERVAL', '1800').to_i
    raise 'OCTOPUS_INTERVAL must be a positive integer' unless @octopus_interval.positive?

    @influx_host = env.fetch('INFLUX_HOST')
    @influx_schema = env.fetch('INFLUX_SCHEMA', 'http')
    @influx_port = env.fetch('INFLUX_PORT', '8086').to_i
    @influx_token = env.fetch('INFLUX_TOKEN')
    @influx_org = env.fetch('INFLUX_ORG')
    @influx_bucket = env.fetch('INFLUX_BUCKET')

    measurement = env['INFLUX_MEASUREMENT']
    @influx_measurement = measurement.nil? || measurement.empty? ? 'Prices' : measurement
  end

  def influx_url
    "#{influx_schema}://#{influx_host}:#{influx_port}"
  end
end
