require 'net/http'
require 'uri'
require 'json'
require 'time'

# Minimal Octopus Energy Germany GraphQL client.
#
# Ported from the ioBroker.calamari adapter's lib/octopusGermany.js, reduced
# to what this collector needs: login/token refresh, account auto-discovery,
# the currently active time-of-use electricity rates, and planned dispatches
# (Octopus Intelligent Go's smart-charging windows).
class Octopus
  ENDPOINT = URI('https://api.oeg-kraken.energy/v1/graphql/')
  TOKEN_REFRESH_MARGIN = 300 # seconds before expiry

  LOGIN_MUTATION = <<~GQL
    mutation krakenTokenAuthentication($email: String!, $password: String!) {
      obtainKrakenToken(input: { email: $email, password: $password }) {
        token
        payload
      }
    }
  GQL

  ACCOUNT_DISCOVERY_QUERY = <<~GQL
    query {
      viewer {
        accounts {
          number
        }
      }
    }
  GQL

  PRICING_QUERY = <<~GQL
    query PricingQuery($accountNumber: String!) {
      account(accountNumber: $accountNumber) {
        allProperties {
          electricityMalos {
            agreements {
              validFrom
              validTo
              unitRateInformation {
                ... on SimpleProductUnitRateInformation {
                  __typename
                  latestGrossUnitRateCentsPerKwh
                }
                ... on TimeOfUseProductUnitRateInformation {
                  __typename
                  rates {
                    latestGrossUnitRateCentsPerKwh
                    timeslotName
                    timeslotActivationRules {
                      activeFromTime
                      activeToTime
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  GQL

  DISPATCHES_QUERY = <<~GQL
    query DispatchesQuery($accountNumber: String!) {
      plannedDispatches(accountNumber: $accountNumber) {
        start
        end
        deltaKwh
      }
    }
  GQL

  def initialize(config, logger)
    @config = config
    @logger = logger
    @token = nil
    @token_expiry = nil
  end

  # Returns { rates: [...], dispatches: [...] } or nil on failure.
  def fetch
    return nil unless ensure_token
    return nil unless (account_number = resolve_account_number)

    rates = fetch_rates(account_number)
    dispatches = fetch_dispatches(account_number)
    return nil unless rates

    { rates:, dispatches: dispatches || [] }
  end

  private

  def resolve_account_number
    return @config.octopus_account_number if @config.octopus_account_number
    return @account_number_cache if @account_number_cache

    response = execute(ACCOUNT_DISCOVERY_QUERY)
    accounts = response&.dig('data', 'viewer', 'accounts')
    if accounts.nil? || accounts.empty?
      @logger.error('No Octopus account found for this login')
      return nil
    end

    number = accounts.first['number']
    @logger.info("Auto-discovered Octopus account number: #{number}")
    @account_number_cache = number
  end

  def fetch_rates(account_number)
    response = execute(PRICING_QUERY, accountNumber: account_number)
    properties = response&.dig('data', 'account', 'allProperties')
    if properties.nil?
      @logger.error("Pricing query failed: #{response&.dig('errors')}")
      return nil
    end

    agreement = current_agreement(properties)
    unless agreement
      @logger.error('No currently valid electricity agreement found')
      return nil
    end

    rate_info = agreement['unitRateInformation']
    case rate_info&.dig('__typename')
    when 'TimeOfUseProductUnitRateInformation'
      (rate_info['rates'] || []).map do |rate|
        {
          name: rate['timeslotName'],
          cents_per_kwh: rate['latestGrossUnitRateCentsPerKwh'].to_f,
          active_from: rate.dig('timeslotActivationRules', 0, 'activeFromTime'),
          active_to: rate.dig('timeslotActivationRules', 0, 'activeToTime'),
        }
      end
    when 'SimpleProductUnitRateInformation'
      [
        {
          name: 'STANDARD',
          cents_per_kwh: rate_info['latestGrossUnitRateCentsPerKwh'].to_f,
          active_from: '00:00:00',
          active_to: '00:00:00',
        },
      ]
    else
      @logger.error("Unknown unitRateInformation type: #{rate_info&.dig('__typename').inspect}")
      nil
    end
  end

  # Picks the agreement that is valid right now (validFrom <= now < validTo),
  # preferring the one with the most recent validFrom in case of overlap.
  def current_agreement(properties)
    now = Time.now
    candidates =
      properties.flat_map { |p| p['electricityMalos'] || [] }
                .flat_map { |malo| malo['agreements'] || [] }
                .select do |agreement|
                  valid_from = agreement['validFrom'] && Time.parse(agreement['validFrom'])
                  valid_to = agreement['validTo'] && Time.parse(agreement['validTo'])
                  (valid_from.nil? || valid_from <= now) && (valid_to.nil? || now < valid_to)
                end

    candidates.max_by { |a| a['validFrom'] ? Time.parse(a['validFrom']) : Time.at(0) }
  end

  def fetch_dispatches(account_number)
    response = execute(DISPATCHES_QUERY, accountNumber: account_number)
    dispatches = response&.dig('data', 'plannedDispatches')
    return [] if dispatches.nil?

    dispatches.map do |d|
      { start: Time.parse(d['start']), end: Time.parse(d['end']), delta_kwh: d['deltaKwh'] }
    end
  end

  def ensure_token
    return true if token_valid?

    login
  end

  def token_valid?
    return false unless @token && @token_expiry

    Time.now.to_i < @token_expiry - TOKEN_REFRESH_MARGIN
  end

  def login
    response = execute(LOGIN_MUTATION, email: @config.octopus_email, password: @config.octopus_password)

    if response&.dig('errors')
      @logger.error("Octopus login failed: #{response['errors']}")
      return false
    end

    token_data = response&.dig('data', 'obtainKrakenToken')
    unless token_data && token_data['token']
      @logger.error("Unexpected login response: #{response.inspect}")
      return false
    end

    @token = token_data['token']
    @token_expiry = token_data.dig('payload', 'exp') || (Time.now.to_i + 3600)
    @logger.info('Octopus login successful')
    true
  rescue StandardError => e
    @logger.error("Error during Octopus login: #{e.message}")
    false
  end

  def execute(query, variables = {})
    http = Net::HTTP.new(ENDPOINT.host, ENDPOINT.port)
    http.use_ssl = ENDPOINT.scheme == 'https'

    request = Net::HTTP::Post.new(ENDPOINT)
    request['Content-Type'] = 'application/json'
    request['Authorization'] = @token if @token
    request.body = { query:, variables: }.to_json

    response = http.request(request)
    JSON.parse(response.body)
  rescue StandardError => e
    @logger.error("Octopus API request failed: #{e.message}")
    nil
  end
end
