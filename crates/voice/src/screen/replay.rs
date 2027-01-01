// ReplayKit hands off BGRA only while this call owns a live capture worker.
use super::{MAX_RAW_BYTES, RawFrame};
use std::sync::{
    Arc, Mutex,
    atomic::{AtomicBool, Ordering},
    mpsc::{Receiver, SyncSender},
};

struct Sink {
    tx: SyncSender<RawFrame>,
    recycle: Receiver<Vec<u8>>,
    pending: Arc<AtomicBool>,
    stop: Arc<AtomicBool>,
}
static SINK: Mutex<Option<Sink>> = Mutex::new(None);

pub(super) struct Capture(Arc<AtomicBool>);
impl Drop for Capture {
    fn drop(&mut self) {
        if let Ok(mut slot) = SINK.lock() {
            if slot.as_ref().is_some_and(|s| Arc::ptr_eq(&s.stop, &self.0)) {
                *slot = None;
            }
        }
    }
}

pub(super) fn attach(
    tx: SyncSender<RawFrame>,
    recycle: Receiver<Vec<u8>>,
    pending: Arc<AtomicBool>,
    stop: Arc<AtomicBool>,
) -> Result<Capture, &'static str> {
    let mut slot = SINK.lock().map_err(|_| "ReplayKit unavailable")?;
    if let Some(old) = slot.replace(Sink {
        tx,
        recycle,
        pending,
        stop: stop.clone(),
    }) {
        old.stop.store(true, Ordering::Release);
    }
    Ok(Capture(stop))
}

pub fn submit(width: u32, height: u32, stride: usize, bytes: &[u8]) -> bool {
    let Some(len) = stride.checked_mul(height as usize) else {
        return false;
    };
    if !(2..=4096).contains(&width)
        || !(2..=4096).contains(&height)
        || stride < width as usize * 4
        || len > MAX_RAW_BYTES
        || len > bytes.len()
    {
        return false;
    }
    let Ok(slot) = SINK.try_lock() else {
        return false;
    };
    let Some(s) = slot.as_ref() else { return false };
    if s.stop.load(Ordering::Acquire) || s.pending.swap(true, Ordering::AcqRel) {
        return false;
    }
    let mut data = s.recycle.try_recv().unwrap_or_default();
    data.clear();
    data.extend_from_slice(&bytes[..len]);
    if s.tx
        .try_send(RawFrame {
            width,
            height,
            stride,
            data,
        })
        .is_err()
    {
        s.pending.store(false, Ordering::Release);
        return false;
    }
    true
}

#[test]
fn bounded_and_stops_on_drop() {
    use std::sync::mpsc::sync_channel;
    let (tx, rx) = sync_channel(1);
    let guard = attach(tx, sync_channel(1).1, Arc::default(), Arc::default()).unwrap();
    assert!(!submit(2, 2, 8, &[0; 15]));
    assert!(!submit(2, 2, usize::MAX, &[]));
    assert!(submit(2, 2, 8, &[3; 16]));
    assert!(!submit(2, 2, 8, &[4; 16]));
    assert_eq!(rx.recv().unwrap().data, vec![3; 16]);
    drop(guard);
    assert!(!submit(2, 2, 8, &[3; 16]));
}
