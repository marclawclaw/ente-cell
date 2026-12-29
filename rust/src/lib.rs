//! Rust core of Ente Cell.
//!
//! `api` is the surface seen by Dart. Everything else is plain Rust that can be
//! tested without Flutter.

pub mod account;
pub mod api;
pub mod connection;
pub mod engine;
pub mod error;
pub mod favourites;
pub mod indexing;
pub mod library;
pub mod ml;
pub mod people;
pub mod photos;

#[cfg(feature = "flutter")]
#[rustfmt::skip]
#[allow(clippy::all, clippy::pedantic, unused_imports, unexpected_cfgs)]
mod frb_generated;
