class Loop
  def self.start(config, logger, octopus, price_builder_class, flux_writer)
    loop do
      result = octopus.fetch

      if result
        points = price_builder_class.build(result[:rates], result[:dispatches])
        flux_writer.push(points)
      else
        logger.warn('Skipping this cycle: could not fetch data from Octopus')
      end

      sleep config.octopus_interval
    end
  end
end
