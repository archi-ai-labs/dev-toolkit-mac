//! Large blocks come straight from the system and go straight back. macOS's allocator keeps freed large blocks as this
//! process's memory without using them again: each message with a 100 MB image left 200 MB more behind, for good.

use std::alloc::{GlobalAlloc, Layout, System};
use std::ffi::c_void;
use std::ptr;

/// Only bodies with images are this large; everyday work stays with the system's allocator.
const LARGE: usize = 8 * 1024 * 1024;
const PAGE: usize = 4096; // the least any Mac has: a mapping is always aligned to it

const PROT_READ_WRITE: i32 = 1 | 2;
const MAP_PRIVATE_ANON: i32 = 0x0002 | 0x1000;

extern "C" {
    fn mmap(at: *mut c_void, len: usize, prot: i32, flags: i32, fd: i32, offset: i64) -> *mut c_void;
    fn munmap(at: *mut c_void, len: usize) -> i32;
}

pub struct Memory;

fn mapped(l: &Layout) -> bool {
    l.size() >= LARGE && l.align() <= PAGE
}

// SAFETY: which of the two a block belongs to follows from its layout alone, and callers hand the same layout back.
unsafe impl GlobalAlloc for Memory {
    unsafe fn alloc(&self, l: Layout) -> *mut u8 {
        if !mapped(&l) {
            return System.alloc(l);
        }
        let at = mmap(ptr::null_mut(), l.size(), PROT_READ_WRITE, MAP_PRIVATE_ANON, -1, 0);
        if at as isize == -1 { ptr::null_mut() } else { at.cast() }
    }
    unsafe fn alloc_zeroed(&self, l: Layout) -> *mut u8 {
        if mapped(&l) { self.alloc(l) } else { System.alloc_zeroed(l) } // a new mapping is all zeros
    }
    unsafe fn dealloc(&self, at: *mut u8, l: Layout) {
        if mapped(&l) {
            munmap(at.cast(), l.size());
        } else {
            System.dealloc(at, l);
        }
    }
    unsafe fn realloc(&self, at: *mut u8, l: Layout, size: usize) -> *mut u8 {
        let next = Layout::from_size_align_unchecked(size, l.align());
        if !mapped(&l) && !mapped(&next) {
            return System.realloc(at, l, size);
        }
        let new = self.alloc(next);
        if !new.is_null() {
            ptr::copy_nonoverlapping(at, new, l.size().min(size));
            self.dealloc(at, l);
        }
        new
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn blocks_keep_their_bytes_across_the_limit() {
        let mut v: Vec<u8> = Vec::new();
        for i in 0..20_000_000u32 {
            v.push(i as u8); // grows from a small block to several mapped ones
        }
        v.truncate(1000);
        v.shrink_to_fit(); // and back
        assert!(v.iter().enumerate().all(|(i, b)| *b == i as u8));
        assert!(vec![0u8; super::LARGE].iter().all(|b| *b == 0));
    }
}
