use std::mem::size_of;
use std::ptr::copy_nonoverlapping;
use std::slice;

use input::{
    DeliveryFailureReason, DeliveryMethod, DeliveryRequest, DeliveryResult, UserVisibleStatus,
};
use windows::Win32::Foundation::{GlobalFree, HANDLE, HGLOBAL};
use windows::Win32::System::DataExchange::{
    CloseClipboard, CountClipboardFormats, EmptyClipboard, GetClipboardData,
    GetClipboardSequenceNumber, IsClipboardFormatAvailable, OpenClipboard, SetClipboardData,
};
use windows::Win32::System::Memory::{GMEM_MOVEABLE, GlobalAlloc, GlobalLock, GlobalUnlock};
use windows::Win32::UI::Input::KeyboardAndMouse::{
    INPUT, INPUT_0, INPUT_KEYBOARD, KEYBD_EVENT_FLAGS, KEYBDINPUT, KEYEVENTF_KEYUP, SendInput,
    VIRTUAL_KEY, VK_CONTROL,
};
use windows::Win32::UI::WindowsAndMessaging::GetForegroundWindow;

const CF_UNICODETEXT_FORMAT: u32 = 13;
const VIRTUAL_KEY_V: u16 = 0x56;

#[derive(Debug, Clone, PartialEq, Eq)]
enum ClipboardSnapshotContent {
    Empty,
    UnicodeText(String),
}

#[derive(Debug, Clone, PartialEq, Eq)]
struct ClipboardSnapshot {
    content: ClipboardSnapshotContent,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum ClipboardFlowFailure {
    ClipboardUnavailable,
    TargetUnavailable,
    InjectionRejected,
    InternalError,
}

pub(crate) fn clipboard_fallback_path(request: &DeliveryRequest) -> DeliveryResult {
    clipboard_fallback_path_with_api(request, &Win32ClipboardFlowApi)
}

pub(crate) fn clipboard_only_path(request: &DeliveryRequest) -> DeliveryResult {
    clipboard_only_path_with_api(request, &Win32ClipboardFlowApi)
}

fn clipboard_fallback_path_with_api(
    request: &DeliveryRequest,
    api: &dyn ClipboardFlowApi,
) -> DeliveryResult {
    let snapshot = match api.snapshot() {
        Ok(snapshot) => snapshot,
        Err(failure) => return map_failure(request, failure),
    };

    if let Err(failure) = api.write_text(&request.text) {
        let _ = api.restore_snapshot(&snapshot);
        return map_failure(request, failure);
    }

    let clipboard_seq_after_write = api.current_sequence_number();
    match api.send_paste() {
        Ok(()) => {
            if let Err(failure) = maybe_restore_snapshot(&snapshot, clipboard_seq_after_write, api)
            {
                return map_failure(request, failure);
            }

            DeliveryResult::clipboard_fallback(
                request.request_id,
                DeliveryMethod::ClipboardPaste,
                DeliveryMethod::ClipboardPaste,
            )
        }
        Err(
            ClipboardFlowFailure::TargetUnavailable
            | ClipboardFlowFailure::InjectionRejected
            | ClipboardFlowFailure::InternalError,
        ) => DeliveryResult::clipboard_fallback(
            request.request_id,
            DeliveryMethod::ClipboardOnly,
            DeliveryMethod::ClipboardPaste,
        ),
        Err(ClipboardFlowFailure::ClipboardUnavailable) => {
            map_failure(request, ClipboardFlowFailure::ClipboardUnavailable)
        }
    }
}

fn clipboard_only_path_with_api(
    request: &DeliveryRequest,
    api: &dyn ClipboardFlowApi,
) -> DeliveryResult {
    match api.write_text(&request.text) {
        Ok(()) => DeliveryResult::clipboard_only(request.request_id),
        Err(failure) => map_failure(request, failure),
    }
}

fn maybe_restore_snapshot(
    snapshot: &ClipboardSnapshot,
    clipboard_seq_after_write: u32,
    api: &dyn ClipboardFlowApi,
) -> Result<(), ClipboardFlowFailure> {
    if api.current_sequence_number() != clipboard_seq_after_write {
        return Ok(());
    }

    api.restore_snapshot(snapshot)
}

fn map_failure(request: &DeliveryRequest, failure: ClipboardFlowFailure) -> DeliveryResult {
    match failure {
        ClipboardFlowFailure::ClipboardUnavailable => DeliveryResult::failure(
            request.request_id,
            DeliveryFailureReason::ClipboardUnavailable,
            UserVisibleStatus::Failed,
        ),
        ClipboardFlowFailure::TargetUnavailable => DeliveryResult::failure(
            request.request_id,
            DeliveryFailureReason::TargetUnavailable,
            UserVisibleStatus::LimitedTarget,
        ),
        ClipboardFlowFailure::InjectionRejected => DeliveryResult::failure(
            request.request_id,
            DeliveryFailureReason::InjectionRejected,
            UserVisibleStatus::LimitedTarget,
        ),
        ClipboardFlowFailure::InternalError => DeliveryResult::failure(
            request.request_id,
            DeliveryFailureReason::InternalError,
            UserVisibleStatus::Failed,
        ),
    }
}

trait ClipboardFlowApi: Send + Sync {
    fn snapshot(&self) -> Result<ClipboardSnapshot, ClipboardFlowFailure>;

    fn write_text(&self, text: &str) -> Result<(), ClipboardFlowFailure>;

    fn send_paste(&self) -> Result<(), ClipboardFlowFailure>;

    fn current_sequence_number(&self) -> u32;

    fn restore_snapshot(&self, snapshot: &ClipboardSnapshot) -> Result<(), ClipboardFlowFailure>;
}

struct Win32ClipboardFlowApi;

impl ClipboardFlowApi for Win32ClipboardFlowApi {
    fn snapshot(&self) -> Result<ClipboardSnapshot, ClipboardFlowFailure> {
        let _guard = ClipboardGuard::open()?;
        let formats = unsafe { CountClipboardFormats() };
        if formats == 0 {
            return Ok(ClipboardSnapshot {
                content: ClipboardSnapshotContent::Empty,
            });
        }

        if unsafe { IsClipboardFormatAvailable(CF_UNICODETEXT_FORMAT) }.is_err() || formats > 1 {
            return Err(ClipboardFlowFailure::ClipboardUnavailable);
        }

        let text = read_unicode_text()?;
        Ok(ClipboardSnapshot {
            content: ClipboardSnapshotContent::UnicodeText(text),
        })
    }

    fn write_text(&self, text: &str) -> Result<(), ClipboardFlowFailure> {
        let _guard = ClipboardGuard::open()?;
        write_unicode_text(text)
    }

    fn send_paste(&self) -> Result<(), ClipboardFlowFailure> {
        let hwnd = unsafe { GetForegroundWindow() };
        if hwnd.0.is_null() {
            return Err(ClipboardFlowFailure::TargetUnavailable);
        }

        let inputs = build_paste_inputs();
        let sent = unsafe {
            SendInput(
                &inputs,
                i32::try_from(size_of::<INPUT>()).expect("INPUT size should fit in i32"),
            )
        };

        if usize::try_from(sent).ok() == Some(inputs.len()) {
            return Ok(());
        }

        if sent == 0 {
            return Err(ClipboardFlowFailure::InjectionRejected);
        }

        Err(ClipboardFlowFailure::InternalError)
    }

    fn current_sequence_number(&self) -> u32 {
        unsafe { GetClipboardSequenceNumber() }
    }

    fn restore_snapshot(&self, snapshot: &ClipboardSnapshot) -> Result<(), ClipboardFlowFailure> {
        let _guard = ClipboardGuard::open()?;
        match &snapshot.content {
            ClipboardSnapshotContent::Empty => clear_clipboard(),
            ClipboardSnapshotContent::UnicodeText(text) => write_unicode_text(text),
        }
    }
}

struct ClipboardGuard;

impl ClipboardGuard {
    fn open() -> Result<Self, ClipboardFlowFailure> {
        unsafe { OpenClipboard(None) }.map_err(|_| ClipboardFlowFailure::ClipboardUnavailable)?;
        Ok(Self)
    }
}

impl Drop for ClipboardGuard {
    fn drop(&mut self) {
        let _ = unsafe { CloseClipboard() };
    }
}

fn read_unicode_text() -> Result<String, ClipboardFlowFailure> {
    let handle = unsafe { GetClipboardData(CF_UNICODETEXT_FORMAT) }
        .map_err(|_| ClipboardFlowFailure::ClipboardUnavailable)?;
    if handle.0.is_null() {
        return Err(ClipboardFlowFailure::ClipboardUnavailable);
    }

    let global = HGLOBAL(handle.0);
    let locked = unsafe { GlobalLock(global) } as *const u16;
    if locked.is_null() {
        return Err(ClipboardFlowFailure::ClipboardUnavailable);
    }

    let mut len = 0usize;
    unsafe {
        while *locked.add(len) != 0 {
            len += 1;
        }
        let slice = slice::from_raw_parts(locked, len);
        let text =
            String::from_utf16(slice).map_err(|_| ClipboardFlowFailure::ClipboardUnavailable);
        let _ = GlobalUnlock(global);
        text
    }
}

fn write_unicode_text(text: &str) -> Result<(), ClipboardFlowFailure> {
    let utf16: Vec<u16> = text.encode_utf16().chain(std::iter::once(0)).collect();
    let byte_len = utf16.len().saturating_mul(size_of::<u16>());
    let global = unsafe { GlobalAlloc(GMEM_MOVEABLE, byte_len) }
        .map_err(|_| ClipboardFlowFailure::ClipboardUnavailable)?;

    let locked = unsafe { GlobalLock(global) } as *mut u16;
    if locked.is_null() {
        unsafe {
            let _ = GlobalFree(Some(global));
        }
        return Err(ClipboardFlowFailure::ClipboardUnavailable);
    }

    unsafe {
        copy_nonoverlapping(utf16.as_ptr(), locked, utf16.len());
        let _ = GlobalUnlock(global);
    }

    clear_clipboard()?;
    match unsafe { SetClipboardData(CF_UNICODETEXT_FORMAT, Some(HANDLE(global.0))) } {
        Ok(_) => Ok(()),
        Err(_) => {
            unsafe {
                let _ = GlobalFree(Some(global));
            }
            Err(ClipboardFlowFailure::ClipboardUnavailable)
        }
    }
}

fn clear_clipboard() -> Result<(), ClipboardFlowFailure> {
    unsafe { EmptyClipboard() }.map_err(|_| ClipboardFlowFailure::ClipboardUnavailable)
}

fn build_paste_inputs() -> Vec<INPUT> {
    vec![
        keyboard_input(VK_CONTROL, false),
        keyboard_input(VIRTUAL_KEY(VIRTUAL_KEY_V), false),
        keyboard_input(VIRTUAL_KEY(VIRTUAL_KEY_V), true),
        keyboard_input(VK_CONTROL, true),
    ]
}

fn keyboard_input(key: VIRTUAL_KEY, key_up: bool) -> INPUT {
    INPUT {
        r#type: INPUT_KEYBOARD,
        Anonymous: INPUT_0 {
            ki: KEYBDINPUT {
                wVk: key,
                wScan: 0,
                dwFlags: if key_up {
                    KEYEVENTF_KEYUP
                } else {
                    KEYBD_EVENT_FLAGS(0)
                },
                time: 0,
                dwExtraInfo: 0,
            },
        },
    }
}

#[cfg(test)]
mod tests {
    use std::sync::Mutex;

    use protocol::{CanonicalUuid, DeliveryMode, DeliveryTarget};

    use super::{
        ClipboardFlowApi, ClipboardFlowFailure, ClipboardSnapshot, ClipboardSnapshotContent,
        clipboard_fallback_path_with_api, clipboard_only_path_with_api,
    };

    #[derive(Debug)]
    struct RecordingClipboardApi {
        snapshot_result: Result<ClipboardSnapshot, ClipboardFlowFailure>,
        write_result: Result<(), ClipboardFlowFailure>,
        paste_result: Result<(), ClipboardFlowFailure>,
        restore_result: Result<(), ClipboardFlowFailure>,
        sequence_numbers: Mutex<Vec<u32>>,
        writes: Mutex<Vec<String>>,
        restored: Mutex<Vec<ClipboardSnapshot>>,
        paste_attempts: Mutex<u32>,
    }

    impl RecordingClipboardApi {
        fn fallback_success() -> Self {
            Self {
                snapshot_result: Ok(ClipboardSnapshot {
                    content: ClipboardSnapshotContent::UnicodeText("existing".to_owned()),
                }),
                write_result: Ok(()),
                paste_result: Ok(()),
                restore_result: Ok(()),
                sequence_numbers: Mutex::new(vec![19, 19]),
                writes: Mutex::new(Vec::new()),
                restored: Mutex::new(Vec::new()),
                paste_attempts: Mutex::new(0),
            }
        }

        fn sequence_changed_after_write() -> Self {
            Self {
                snapshot_result: Ok(ClipboardSnapshot {
                    content: ClipboardSnapshotContent::UnicodeText("existing".to_owned()),
                }),
                write_result: Ok(()),
                paste_result: Ok(()),
                restore_result: Ok(()),
                sequence_numbers: Mutex::new(vec![41, 42]),
                writes: Mutex::new(Vec::new()),
                restored: Mutex::new(Vec::new()),
                paste_attempts: Mutex::new(0),
            }
        }

        fn unpreservable_clipboard() -> Self {
            Self {
                snapshot_result: Err(ClipboardFlowFailure::ClipboardUnavailable),
                write_result: Ok(()),
                paste_result: Ok(()),
                restore_result: Ok(()),
                sequence_numbers: Mutex::new(Vec::new()),
                writes: Mutex::new(Vec::new()),
                restored: Mutex::new(Vec::new()),
                paste_attempts: Mutex::new(0),
            }
        }

        fn clipboard_only_success() -> Self {
            Self {
                snapshot_result: Ok(ClipboardSnapshot {
                    content: ClipboardSnapshotContent::Empty,
                }),
                write_result: Ok(()),
                paste_result: Ok(()),
                restore_result: Ok(()),
                sequence_numbers: Mutex::new(Vec::new()),
                writes: Mutex::new(Vec::new()),
                restored: Mutex::new(Vec::new()),
                paste_attempts: Mutex::new(0),
            }
        }
    }

    impl ClipboardFlowApi for RecordingClipboardApi {
        fn snapshot(&self) -> Result<ClipboardSnapshot, ClipboardFlowFailure> {
            self.snapshot_result.clone()
        }

        fn write_text(&self, text: &str) -> Result<(), ClipboardFlowFailure> {
            self.writes.lock().unwrap().push(text.to_owned());
            self.write_result
        }

        fn send_paste(&self) -> Result<(), ClipboardFlowFailure> {
            *self.paste_attempts.lock().unwrap() += 1;
            self.paste_result
        }

        fn current_sequence_number(&self) -> u32 {
            let mut seqs = self.sequence_numbers.lock().unwrap();
            if seqs.is_empty() {
                return 0;
            }
            seqs.remove(0)
        }

        fn restore_snapshot(
            &self,
            snapshot: &ClipboardSnapshot,
        ) -> Result<(), ClipboardFlowFailure> {
            self.restored.lock().unwrap().push(snapshot.clone());
            self.restore_result
        }
    }

    #[test]
    fn automatic_fallback_reports_clipboard_recovery_and_restores_when_safe() {
        let request = sample_request("hello clipboard");
        let api = RecordingClipboardApi::fallback_success();

        let result = clipboard_fallback_path_with_api(&request, &api);

        assert_eq!(
            result.user_visible_status,
            input::UserVisibleStatus::ClipboardFallback
        );
        assert_eq!(
            result.success_method,
            Some(input::DeliveryMethod::ClipboardPaste)
        );
        assert_eq!(
            result.fallback_to,
            Some(input::DeliveryMethod::ClipboardPaste)
        );
        assert_eq!(api.writes.lock().unwrap().as_slice(), ["hello clipboard"]);
        assert_eq!(api.restored.lock().unwrap().len(), 1);
        assert_eq!(*api.paste_attempts.lock().unwrap(), 1);
    }

    #[test]
    fn fallback_skips_restore_if_clipboard_sequence_changed() {
        let request = sample_request("changed");
        let api = RecordingClipboardApi::sequence_changed_after_write();

        let result = clipboard_fallback_path_with_api(&request, &api);

        assert_eq!(
            result.user_visible_status,
            input::UserVisibleStatus::ClipboardFallback
        );
        assert!(api.restored.lock().unwrap().is_empty());
    }

    #[test]
    fn fallback_fails_when_clipboard_snapshot_cannot_be_preserved() {
        let request = sample_request("blocked");
        let api = RecordingClipboardApi::unpreservable_clipboard();

        let result = clipboard_fallback_path_with_api(&request, &api);

        assert_eq!(
            result.fail_reason,
            Some(input::DeliveryFailureReason::ClipboardUnavailable)
        );
        assert_eq!(result.success_method, None);
        assert!(api.writes.lock().unwrap().is_empty());
    }

    #[test]
    fn clipboard_only_mode_writes_without_paste() {
        let request = clipboard_only_request("clipboard-only");
        let api = RecordingClipboardApi::clipboard_only_success();

        let result = clipboard_only_path_with_api(&request, &api);

        assert_eq!(
            result.user_visible_status,
            input::UserVisibleStatus::ClipboardOnly
        );
        assert_eq!(
            result.success_method,
            Some(input::DeliveryMethod::ClipboardOnly)
        );
        assert_eq!(api.writes.lock().unwrap().as_slice(), ["clipboard-only"]);
        assert_eq!(*api.paste_attempts.lock().unwrap(), 0);
    }

    fn sample_request(text: &str) -> input::DeliveryRequest {
        input::DeliveryRequest {
            request_id: CanonicalUuid::parse_str("11111111-1111-1111-1111-111111111111").unwrap(),
            text: text.to_owned(),
            protocol_mode: DeliveryMode::Commit,
            target: DeliveryTarget::Focused,
            desktop_mode: input::DesktopDeliveryMode::Automatic,
        }
    }

    fn clipboard_only_request(text: &str) -> input::DeliveryRequest {
        input::DeliveryRequest {
            desktop_mode: input::DesktopDeliveryMode::ClipboardOnly,
            ..sample_request(text)
        }
    }
}
