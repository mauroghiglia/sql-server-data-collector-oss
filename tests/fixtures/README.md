# Synthetic fixtures

Offline tests start with [synthetic examples](../../config/) and use [test helpers](../unit/Configuration.Helpers.ps1) to generate independent inputs. Use raw JSON for repeated-key cases so deserialization cannot discard the condition. Keep temporary files in Pester's TestDrive. Never include customer configurations, endpoints, credentials or collector output.
