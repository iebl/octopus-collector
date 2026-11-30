require 'logger'

$stdout.sync = true

require_relative 'config'
require_relative 'octopus'
require_relative 'price_builder'
require_relative 'flux_writer'
require_relative 'loop'

logger = Logger.new($stdout)
config = Config.from_env

octopus = Octopus.new(config, logger)
flux_writer = FluxWriter.new(config, logger)

logger.info("Starting octopus-collector (interval: #{config.octopus_interval}s, measurement: #{config.influx_measurement})")

Loop.start(config, logger, octopus, PriceBuilder, flux_writer)
