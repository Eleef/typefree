use std::fs;
use std::net::{IpAddr, Ipv4Addr};
use std::path::{Path, PathBuf};

use base64::Engine as _;
use base64::engine::general_purpose::URL_SAFE_NO_PAD;
use rcgen::{CertificateParams, DistinguishedName, DnType, KeyPair, SanType};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use thiserror::Error;

use crate::config::VoiceInputPaths;

const TLS_METADATA_SCHEMA_VERSION: u8 = 1;
const CERT_PEM_FILE: &str = "desktop-cert.pem";
const KEY_PEM_FILE: &str = "desktop-key.pem";
const METADATA_FILE: &str = "desktop-cert.json";

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum CertificateStatus {
    Generated,
    Existing,
}

#[derive(Debug, Clone)]
pub struct DesktopTlsMaterial {
    pub tls_spki_sha256: String,
    pub public_key_base64: String,
    pub status: CertificateStatus,
}

#[derive(Debug, Error)]
pub enum TlsMaterialError {
    #[error("failed to create certificate directory at '{path}': {source}")]
    CreateDirectory {
        path: String,
        #[source]
        source: std::io::Error,
    },
    #[error("failed to read TLS metadata at '{path}': {source}")]
    ReadMetadata {
        path: String,
        #[source]
        source: std::io::Error,
    },
    #[error("failed to parse TLS metadata at '{path}': {source}")]
    ParseMetadata {
        path: String,
        #[source]
        source: serde_json::Error,
    },
    #[error("failed to write TLS file at '{path}': {source}")]
    WriteFile {
        path: String,
        #[source]
        source: std::io::Error,
    },
    #[error("failed to serialize TLS metadata: {0}")]
    SerializeMetadata(String),
    #[error("failed to generate self-signed certificate: {0}")]
    GenerateCertificate(String),
    #[error("failed to read TLS key file at '{path}': {source}")]
    ReadKeyFile {
        path: String,
        #[source]
        source: std::io::Error,
    },
}

#[derive(Debug, Clone)]
pub struct TlsMaterialStore {
    paths: VoiceInputPaths,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct TlsMetadata {
    schema_version: u8,
    tls_spki_sha256: String,
    generated_at: u64,
    cert_file: String,
    key_file: String,
}

impl TlsMaterialStore {
    #[must_use]
    pub fn new(paths: VoiceInputPaths) -> Self {
        Self { paths }
    }

    #[must_use]
    pub fn paths(&self) -> &VoiceInputPaths {
        &self.paths
    }

    pub fn load_or_create(
        &self,
        pc_name: &str,
        private_ipv4s: &[Ipv4Addr],
        now_ms: u64,
    ) -> Result<DesktopTlsMaterial, TlsMaterialError> {
        let certs_dir = self.paths.certs_dir();
        fs::create_dir_all(&certs_dir).map_err(|source| TlsMaterialError::CreateDirectory {
            path: certs_dir.display().to_string(),
            source,
        })?;

        let metadata_path = certs_dir.join(METADATA_FILE);
        let cert_path = certs_dir.join(CERT_PEM_FILE);
        let key_path = certs_dir.join(KEY_PEM_FILE);

        if metadata_path.exists() && cert_path.exists() && key_path.exists() {
            let raw = fs::read_to_string(&metadata_path).map_err(|source| {
                TlsMaterialError::ReadMetadata {
                    path: metadata_path.display().to_string(),
                    source,
                }
            })?;
            let metadata: TlsMetadata =
                serde_json::from_str(&raw).map_err(|source| TlsMaterialError::ParseMetadata {
                    path: metadata_path.display().to_string(),
                    source,
                })?;

            return Ok(DesktopTlsMaterial {
                tls_spki_sha256: metadata.tls_spki_sha256,
                public_key_base64: load_public_key_base64(&key_path)?,
                status: CertificateStatus::Existing,
            });
        }

        let (cert_pem, key_pem, tls_spki_sha256, public_key_base64) =
            generate_tls_material(pc_name, private_ipv4s)
                .map_err(TlsMaterialError::GenerateCertificate)?;

        write_text_file(&cert_path, &cert_pem)?;
        write_text_file(&key_path, &key_pem)?;

        let metadata = TlsMetadata {
            schema_version: TLS_METADATA_SCHEMA_VERSION,
            tls_spki_sha256,
            generated_at: now_ms,
            cert_file: CERT_PEM_FILE.to_owned(),
            key_file: KEY_PEM_FILE.to_owned(),
        };
        write_json_file(&metadata_path, &metadata)?;

        Ok(DesktopTlsMaterial {
            tls_spki_sha256: metadata.tls_spki_sha256,
            public_key_base64,
            status: CertificateStatus::Generated,
        })
    }
}

fn generate_tls_material(
    pc_name: &str,
    private_ipv4s: &[Ipv4Addr],
) -> Result<(String, String, String, String), String> {
    let mut params =
        CertificateParams::new(vec!["localhost".to_owned()]).map_err(|error| error.to_string())?;

    let mut distinguished_name = DistinguishedName::new();
    distinguished_name.push(DnType::CommonName, pc_name);
    params.distinguished_name = distinguished_name;

    params.subject_alt_names.push(SanType::DnsName(
        "localhost"
            .try_into()
            .expect("localhost should always be a valid DNS SAN"),
    ));

    for private_ipv4 in private_ipv4s {
        params
            .subject_alt_names
            .push(SanType::IpAddress(IpAddr::V4(*private_ipv4)));
    }

    let key_pair = KeyPair::generate().map_err(|error| error.to_string())?;
    let cert = params
        .self_signed(&key_pair)
        .map_err(|error| error.to_string())?;
    let cert_pem = cert.pem();
    let key_pem = key_pair.serialize_pem();
    let public_key_der = key_pair.public_key_der();
    let tls_spki_sha256 = URL_SAFE_NO_PAD.encode(Sha256::digest(&public_key_der));
    let public_key_base64 = URL_SAFE_NO_PAD.encode(&public_key_der);

    Ok((cert_pem, key_pem, tls_spki_sha256, public_key_base64))
}

fn write_text_file(path: &Path, contents: &str) -> Result<(), TlsMaterialError> {
    let temp_path = path.with_extension("tmp");
    fs::write(&temp_path, contents).map_err(|source| TlsMaterialError::WriteFile {
        path: temp_path.display().to_string(),
        source,
    })?;
    fs::rename(&temp_path, path).map_err(|source| TlsMaterialError::WriteFile {
        path: path.display().to_string(),
        source,
    })?;
    Ok(())
}

fn write_json_file(path: &PathBuf, metadata: &TlsMetadata) -> Result<(), TlsMaterialError> {
    let serialized = serde_json::to_vec_pretty(metadata)
        .map_err(|error| TlsMaterialError::SerializeMetadata(error.to_string()))?;
    let temp_path = path.with_extension("tmp");
    fs::write(&temp_path, serialized).map_err(|source| TlsMaterialError::WriteFile {
        path: temp_path.display().to_string(),
        source,
    })?;
    fs::rename(&temp_path, path).map_err(|source| TlsMaterialError::WriteFile {
        path: path.display().to_string(),
        source,
    })?;
    Ok(())
}

fn load_public_key_base64(path: &Path) -> Result<String, TlsMaterialError> {
    let raw = fs::read_to_string(path).map_err(|source| TlsMaterialError::ReadKeyFile {
        path: path.display().to_string(),
        source,
    })?;
    let key_pair = KeyPair::from_pem(&raw)
        .map_err(|error| TlsMaterialError::GenerateCertificate(error.to_string()))?;
    Ok(URL_SAFE_NO_PAD.encode(key_pair.public_key_der()))
}
