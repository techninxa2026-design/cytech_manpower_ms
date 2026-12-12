# Member appeals, Engineer notices and workforce availability (Android 1.4.3)

This Flutter app uses GetX for session-based navigation and `ProductionAppStore` to talk to
`https://cytechbd.com/api/v1/manpower`. The backend is always authoritative; a
local button never grants roles or confirms a request without a successful server response.

## Effective role and screen availability

- **Member assigned to a group as member:** Appeal entry on the first Overview and Appeals screen.
  Choose illness, family emergency, urgent personal matter, medical appointment, transport issue or
  other reason; optionally explain (required for Other). Only pending appeals may be cancelled.
- **Engineer assigned to an active group:** Publish public notices and review appeals for that group.
  Engineer approval is provisional and never considered final.
- **Supervisor assigned to an active group:** Publish public notices and view Worker Availability.
  Supervisors cannot approve member appeals by virtue of their Supervisor role.
- **Manpower Admin:** Review every member appeal, issue the final second approval or reject, publish
  work notices and view Worker Availability. A rejected or cancelled appeal cannot be approved.
- Workers with multiple roles use their **actual group assignment**, not their self-requested role.

## Work notice and availability

New notices specify a responsible team and target a selected set of active workers in that team.
A single confirmed notice reserves each selected worker for the complete date. Trying to book a
worker twice for the same date, or assign a worker with a fully approved appeal, returns HTTP 409.
Until both Engineer and Admin approve an appeal it does not reserve leave.

The Availability page supports a work date, name search, and available/unavailable filters.
It displays workers' names and status. For notices outside the viewer's team, the backend returns
a null team name and company; the Android app never reconstructs private details from other
screens. Legacy notices without a stored team still count as bookings but hide team details.

## Shared API

- `GET /appeals`: role-filtered requests plus safe review flags.
- `POST /appeals`: submit member appeal.
- `POST /appeals/{id}/cancel`: cancel own pending appeal.
- `POST /appeals/{id}/engineer`: group Engineer first approval/rejection.
- `POST /appeals/{id}/admin`: Admin second approval/rejection.
- `GET /availability?date=yyyy-MM-dd`: access-controlled daily workforce availability.
- `POST /notices`: new requests include `teamId`; the backend prevents conflicting reservations.

## Validation and deployment order

First deploy the matching **web/API and SQL migration**, then verify the entire two-stage flow,
private cross-team visibility, and booking conflicts with real roles. Run Flutter analysis,
widget tests and APK compilation. For a distributed update, use a release signed with the
**existing** key, with version code 9 or above; a debug APK is only for QA.

Do not claim Google Play readiness without current account deletion/privacy compliance and
physical-device camera/OCR/notification tests.
