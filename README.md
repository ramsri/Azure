# Azure Scripts

A collection of Azure-focused PowerShell utilities and small automation scripts.

## Structure

- `scripts/azure-resource-pim-activation/`
  - Activates eligible Azure resource PIM roles for a user
  - Summarizes current active coverage
  - Warns about eligible assignments nearing expiry

## Current Scripts

### Azure Resource PIM Activation

Path:

- `scripts/azure-resource-pim-activation/`

Main script:

- `scripts/azure-resource-pim-activation/activate-pim.ps1`

Documentation:

- `scripts/azure-resource-pim-activation/README.md`

## Goal Of This Repository

This repository is intended to hold small, practical Azure administration and automation scripts that can be reused, improved, and published over time.

## Notes

- Scripts are kept in subfolders so each tool can include its own documentation and supporting files.
- The current focus is simple, shareable automation rather than large admin frameworks.
