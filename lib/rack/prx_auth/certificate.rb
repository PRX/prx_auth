require "json/jwt"
require "net/http"

module Rack
  class PrxAuth
    class Certificate
      EXPIRES_IN = 43200
      DEFAULT_CERT_LOC = URI("https://id.prx.org/api/v1/certs")

      attr_reader :cert_location

      def initialize(cert_uri = nil)
        @cert_location = cert_uri.nil? ? DEFAULT_CERT_LOC : URI(cert_uri)
        @certificates = []
      end

      def valid?(token)
        public_keys.any? do |k|
          JSON::JWT.decode(token, k)
          true
        rescue JSON::JWT::VerificationFailed
          false
        end
      end

      private

      def public_keys
        certificates.map(&:public_key)
      end

      def certificates
        if @certificates.empty? || needs_refresh?
          @certificates = fetch
        end
        @certificates
      end

      def fetch
        certs = JSON.parse(fetch_http)
        cert_strings = certs["certificates"].values
        @refresh_at = Time.now.to_i + EXPIRES_IN
        cert_strings.map { |s| OpenSSL::X509::Certificate.new(s) }
      end

      def fetch_http(retries = 2, sleep_seconds = 0.5)
        host = cert_location.host
        port = cert_location.port
        path = cert_location.path
        ssl = cert_location.scheme == "https"
        res = Net::HTTP.start(host, port, use_ssl: ssl) { |http| http.request_get(path) }

        if res.is_a?(Net::HTTPSuccess)
          res.body
        elsif res.code.to_i >= 500 && retries > 0
          sleep sleep_seconds
          fetch_http(retries - 1, sleep_seconds)
        else
          raise "Got #{res.code} from #{cert_location}"
        end
      end

      def needs_refresh?
        expired? || @refresh_at <= Time.now.to_i
      end

      def expired?
        @certificates.all? { |c| c.not_after < Time.now }
      end
    end
  end
end
