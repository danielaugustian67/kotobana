-- Separate database for go test, so its TRUNCATEs never touch dev data. Runs only on a fresh volume.
CREATE DATABASE kotobana_test;
