## 1.0.1
- Example added
- Minor updates to documentation
- No functional changes

## 1.0.0
Initial release contains:
- Isolate Executor & Worker Interface
    - Start workers processes
    - Keep-Alive child isolate option
    - Messaging between parent and child
    - Progress reporting
    - Cancellation and error handling
    - Worker method registry
- Messaging
    - One-to-many & many-to-many pipes
    - One-to-one loss-less directed pipes
- Standardized message definition
- Busy state / concurrency tracking
- Wait utility (fixed, random, conditional)
- Sample test cases demonstrating features