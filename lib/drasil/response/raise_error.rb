# frozen_string_literal: true

module Drasil
  module Response
    # @return [URI] a cópia da URL sem query string nem fragmento
    def self.url_without_query(url)
      copy = url.dup
      copy.query = nil
      copy.fragment = nil
      copy
    end

    # Levanta o erro Drasil do status da resposta.
    #
    # O erro não carrega segredo: a mensagem traz a URL sem query string, e o
    # hash `response[:request]` traz os nomes dos headers enviados com os
    # valores filtrados, sem o corpo nem os parâmetros da requisição.
    class RaiseError < Faraday::Response::RaiseError
      FILTERED = '[FILTERED]'

      STATUS_ERRORS = {
        400 => Drasil::BadRequestError,
        401 => Drasil::UnauthorizedError,
        402 => Drasil::PaymentRequiredError,
        403 => Drasil::ForbiddenError,
        404 => Drasil::ResourceNotFound,
        408 => Drasil::RequestTimeoutError,
        409 => Drasil::ConflictError,
        422 => Drasil::UnprocessableEntityError,
        429 => Drasil::TooManyRequestsError
      }.freeze

      def on_complete(env)
        status = env[:status]

        case status
        when nil
          raise Drasil::NilStatusError, response_values(env)
        when 407
          # mimic the behavior that we get with proxy requests with HTTPS
          raise Drasil::ProxyAuthError.new(%(407 "Proxy Authentication Required"), response_values(env))
        when 300...400
          raise Drasil::RedirectError.new(message_for(env), response_values(env))
        when ClientErrorStatuses
          raise STATUS_ERRORS.fetch(status, Drasil::ClientError).new(message_for(env), response_values(env))
        when ServerErrorStatuses
          raise Drasil::ServerError.new(message_for(env), response_values(env))
        end
      end

      def response_values(env)
        {
          status: env.status,
          headers: env.response_headers,
          body: env.body,
          request: {
            method: env.method,
            url: Response.url_without_query(env.url),
            url_path: env.url.path,
            headers: env.request_headers.to_h.transform_values { FILTERED }
          }
        }
      end

      private

      def message_for(env)
        "the server responded with status #{env.status} for #{env.method.to_s.upcase} " \
          "#{Response.url_without_query(env.url)}"
      end
    end
  end
end
