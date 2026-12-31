use serde::{Deserialize, Serialize};
use thiserror::Error;

/// Platform-agnostic HTTP request passed into [`HttpClient::send`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct HttpRequest {
    pub method: String,
    pub url: String,
    pub headers: Vec<(String, String)>,
    pub body: Vec<u8>,
}

/// Platform-agnostic HTTP response returned by [`HttpClient::send`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct HttpResponse {
    pub status_code: u16,
    pub headers: Vec<(String, String)>,
    pub body: Vec<u8>,
}

impl HttpResponse {
    pub fn is_success(&self) -> bool {
        (200..300).contains(&self.status_code)
    }

    pub fn text(&self) -> Result<String, ConnectorError> {
        String::from_utf8(self.body.clone())
            .map_err(|err| ConnectorError::ResponseParse(format!("invalid UTF-8 body: {err}")))
    }
}

/// Errors produced by Strava, Garmin Connect Personal, or Intervals.icu connectors.
#[derive(Debug, Error, PartialEq, Eq)]
pub enum ConnectorError {
    #[error("HTTP transport error: {0}")]
    Transport(String),
    #[error("HTTP status {status_code}: {body}")]
    HttpStatus { status_code: u16, body: String },
    #[error("failed to parse API response: {0}")]
    ResponseParse(String),
    #[error(
        "direct activity upload is not supported on Garmin Connect Personal API (read-only); \
         use 1-click .fit share/export or upgrade to Starter Tier partner access"
    )]
    GarminPushUnsupportedOnPersonalTier,
}

/// Trait implemented by platform HTTP stacks (Dart/Flutter/reqwest) and unit-test mocks.
pub trait HttpClient {
    fn send(&self, request: HttpRequest) -> Result<HttpResponse, ConnectorError>;
}

/// Sanitizes multipart header parameter values by stripping CR/LF, NUL, quotes,
/// and backslashes to prevent header injection.
pub fn sanitize_multipart_token(raw: &str) -> String {
    raw.chars()
        .filter(|&c| !matches!(c, '\r' | '\n' | '\0' | '"' | '\\'))
        .collect()
}

/// Builds a `multipart/form-data` request body, sanitizing header values and
/// extending the boundary until it does not collide with `file_bytes` or fields.
/// Returns `(effective_boundary, body_bytes)`.
pub fn build_multipart_body(
    base_boundary: &str,
    fields: &[(&str, &str)],
    file_field: &str,
    filename: &str,
    content_type: &str,
    file_bytes: &[u8],
) -> (String, Vec<u8>) {
    let mut boundary = sanitize_multipart_token(base_boundary);
    if boundary.is_empty() {
        boundary = "----CyklotrenazerBoundary".into();
    }
    while bytes_contain(file_bytes, boundary.as_bytes())
        || fields.iter().any(|(_, v)| v.contains(&boundary))
    {
        boundary.push('X');
    }

    let safe_file_field = sanitize_multipart_token(file_field);
    let safe_filename = sanitize_multipart_token(filename);
    let safe_ct = sanitize_multipart_token(content_type);

    let mut body = Vec::with_capacity(file_bytes.len() + 512);
    for &(name, value) in fields {
        let safe_name = sanitize_multipart_token(name);
        body.extend_from_slice(
            format!(
                "--{boundary}\r\nContent-Disposition: form-data; name=\"{safe_name}\"\r\n\r\n{value}\r\n"
            )
            .as_bytes(),
        );
    }
    body.extend_from_slice(
        format!(
            "--{boundary}\r\nContent-Disposition: form-data; name=\"{safe_file_field}\"; \
             filename=\"{safe_filename}\"\r\nContent-Type: {safe_ct}\r\n\r\n"
        )
        .as_bytes(),
    );
    body.extend_from_slice(file_bytes);
    body.extend_from_slice(format!("\r\n--{boundary}--\r\n").as_bytes());
    (boundary, body)
}

fn bytes_contain(haystack: &[u8], needle: &[u8]) -> bool {
    !needle.is_empty() && haystack.windows(needle.len()).any(|w| w == needle)
}

/// Percent-encodes arbitrary strings for safe inclusion in URL path segments or query values.
pub(crate) fn form_urlencode(value: &str) -> String {
    let mut out = String::with_capacity(value.len());
    for byte in value.bytes() {
        match byte {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => {
                out.push(byte as char);
            }
            _ => out.push_str(&format!("%{byte:02X}")),
        }
    }
    out
}

/// Minimal RFC 4648 standard Base64 encoder for HTTP Basic authorization headers.
pub(crate) fn base64_encode(input: &[u8]) -> String {
    const ALPHABET: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = String::with_capacity(input.len().div_ceil(3) * 4);
    for chunk in input.chunks(3) {
        let b0 = u32::from(chunk[0]);
        let b1 = if chunk.len() > 1 {
            u32::from(chunk[1])
        } else {
            0
        };
        let b2 = if chunk.len() > 2 {
            u32::from(chunk[2])
        } else {
            0
        };
        let triple = (b0 << 16) | (b1 << 8) | b2;
        out.push(ALPHABET[((triple >> 18) & 0x3F) as usize] as char);
        out.push(ALPHABET[((triple >> 12) & 0x3F) as usize] as char);
        if chunk.len() > 1 {
            out.push(ALPHABET[((triple >> 6) & 0x3F) as usize] as char);
        } else {
            out.push('=');
        }
        if chunk.len() > 2 {
            out.push(ALPHABET[(triple & 0x3F) as usize] as char);
        } else {
            out.push('=');
        }
    }
    out
}

pub(crate) fn ensure_success(resp: HttpResponse) -> Result<HttpResponse, ConnectorError> {
    if resp.is_success() {
        Ok(resp)
    } else {
        let body = String::from_utf8_lossy(&resp.body).into_owned();
        Err(ConnectorError::HttpStatus {
            status_code: resp.status_code,
            body,
        })
    }
}
