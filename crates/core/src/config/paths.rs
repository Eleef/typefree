use std::env;
use std::path::{Path, PathBuf};

use super::runtime_config::ConfigError;

const APP_NAME: &str = "VoiceInputBridge";

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct VoiceInputPaths {
    appdata_root: PathBuf,
    localappdata_root: PathBuf,
}

impl VoiceInputPaths {
    pub fn from_environment() -> Result<Self, ConfigError> {
        let appdata = env::var("APPDATA").map_err(|_| ConfigError::MissingEnv("APPDATA"))?;
        let localappdata =
            env::var("LOCALAPPDATA").map_err(|_| ConfigError::MissingEnv("LOCALAPPDATA"))?;

        Ok(Self::from_roots(appdata, localappdata))
    }

    pub fn from_roots(
        appdata_root: impl Into<PathBuf>,
        localappdata_root: impl Into<PathBuf>,
    ) -> Self {
        Self {
            appdata_root: appdata_root.into().join(APP_NAME),
            localappdata_root: localappdata_root.into().join(APP_NAME),
        }
    }

    #[must_use]
    pub fn appdata_root(&self) -> &Path {
        &self.appdata_root
    }

    #[must_use]
    pub fn localappdata_root(&self) -> &Path {
        &self.localappdata_root
    }

    #[must_use]
    pub fn config_path(&self) -> PathBuf {
        self.appdata_root.join("config.json")
    }

    #[must_use]
    pub fn state_dir(&self) -> PathBuf {
        self.appdata_root.join("state")
    }

    #[must_use]
    pub fn certs_dir(&self) -> PathBuf {
        self.appdata_root.join("certs")
    }

    #[must_use]
    pub fn logs_dir(&self) -> PathBuf {
        self.localappdata_root.join("logs")
    }

    #[must_use]
    pub fn diagnostics_dir(&self) -> PathBuf {
        self.localappdata_root.join("diagnostics")
    }
}
