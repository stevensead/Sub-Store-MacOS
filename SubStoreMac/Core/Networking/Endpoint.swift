import Foundation

struct Endpoint<Response: Sendable>: Sendable {
  typealias Decoder = @Sendable (Data, HTTPURLResponse) throws -> Response

  let method: HTTPMethod
  let pathSegments: [String]
  let queryItems: [URLQueryItem]
  let body: Data?
  let timeout: TimeInterval
  let decode: Decoder

  init(
    method: HTTPMethod,
    pathSegments: [String],
    queryItems: [URLQueryItem] = [],
    body: Data? = nil,
    timeout: TimeInterval = 30,
    decode: @escaping Decoder
  ) {
    self.method = method
    self.pathSegments = pathSegments
    self.queryItems = queryItems
    self.body = body
    self.timeout = timeout
    self.decode = decode
  }
}

extension Endpoint where Response: Decodable {
  static func envelope(
    _ responseType: Response.Type = Response.self,
    method: HTTPMethod = .get,
    pathSegments: [String],
    queryItems: [URLQueryItem] = [],
    body: Data? = nil,
    timeout: TimeInterval = 30,
    decoder: JSONDecoder = JSONDecoder()
  ) -> Endpoint<Response> {
    Endpoint(
      method: method,
      pathSegments: pathSegments,
      queryItems: queryItems,
      body: body,
      timeout: timeout
    ) { data, response in
      try ResponseDecoder.decodeEnvelope(
        responseType,
        data: data,
        response: response,
        decoder: decoder
      )
    }
  }
}

extension Endpoint where Response == Data {
  static func rawData(
    method: HTTPMethod = .get,
    pathSegments: [String],
    queryItems: [URLQueryItem] = [],
    body: Data? = nil,
    timeout: TimeInterval = 60
  ) -> Endpoint<Data> {
    Endpoint(
      method: method,
      pathSegments: pathSegments,
      queryItems: queryItems,
      body: body,
      timeout: timeout
    ) { data, response in
      try ResponseDecoder.validateHTTP(data: data, response: response)
      return data
    }
  }
}

extension Endpoint where Response == DownloadedFile {
  static func downloadedFile(
    method: HTTPMethod = .get,
    pathSegments: [String],
    queryItems: [URLQueryItem] = [],
    body: Data? = nil,
    timeout: TimeInterval = 60
  ) -> Endpoint<DownloadedFile> {
    Endpoint(
      method: method,
      pathSegments: pathSegments,
      queryItems: queryItems,
      body: body,
      timeout: timeout
    ) { data, response in
      try ResponseDecoder.validateHTTP(data: data, response: response)
      return DownloadedFile(
        data: data,
        suggestedFilename: ResponseDecoder.filename(from: response),
        headers: response.allHeaderFields.reduce(into: [:]) { result, item in
          result[String(describing: item.key)] = String(describing: item.value)
        }
      )
    }
  }
}

extension Endpoint where Response == EmptyResponse {
  static func emptyEnvelope(
    method: HTTPMethod,
    pathSegments: [String],
    queryItems: [URLQueryItem] = [],
    body: Data? = nil,
    timeout: TimeInterval = 30
  ) -> Endpoint<EmptyResponse> {
    Endpoint(
      method: method,
      pathSegments: pathSegments,
      queryItems: queryItems,
      body: body,
      timeout: timeout
    ) { data, response in
      try ResponseDecoder.decodeEmptyEnvelope(data: data, response: response)
    }
  }
}

private enum ResponseDecoder {
  static func decodeEnvelope<Value: Decodable & Sendable>(
    _ type: Value.Type,
    data: Data,
    response: HTTPURLResponse,
    decoder: JSONDecoder
  ) throws -> Value {
    guard (200..<300).contains(response.statusCode) else {
      throw httpError(data: data, statusCode: response.statusCode, decoder: decoder)
    }

    let envelope: APIEnvelope<Value>
    do {
      envelope = try decoder.decode(APIEnvelope<Value>.self, from: data)
    } catch {
      throw NetworkError.decoding
    }

    guard envelope.status == "success" else {
      if let error = envelope.error {
        throw NetworkError.business(error)
      }
      throw NetworkError.invalidResponse
    }

    guard let value = envelope.data else {
      throw NetworkError.missingData
    }
    return value
  }

  static func validateHTTP(data: Data, response: HTTPURLResponse) throws {
    guard (200..<300).contains(response.statusCode) else {
      throw httpError(data: data, statusCode: response.statusCode, decoder: JSONDecoder())
    }
  }

  static func decodeEmptyEnvelope(data: Data, response: HTTPURLResponse) throws -> EmptyResponse {
    guard (200..<300).contains(response.statusCode) else {
      throw httpError(data: data, statusCode: response.statusCode, decoder: JSONDecoder())
    }
    guard
      let object = try? JSONDecoder().decode(APIEnvelope<JSONValue>.self, from: data),
      object.status == "success"
    else {
      throw NetworkError.invalidResponse
    }
    return EmptyResponse()
  }

  static func filename(from response: HTTPURLResponse) -> String? {
    response.suggestedFilename
  }

  private static func httpError(
    data: Data,
    statusCode: Int,
    decoder: JSONDecoder
  ) -> NetworkError {
    if let envelope = try? decoder.decode(APIEnvelope<JSONValue>.self, from: data),
      let error = envelope.error
    {
      return .business(error)
    }

    let plainText = String(data: data, encoding: .utf8)?
      .trimmingCharacters(in: .whitespacesAndNewlines)
    return .httpStatus(
      code: statusCode,
      message: plainText?.isEmpty == false ? plainText : nil
    )
  }
}
