;; CuratorDAO - Community-weighted curation for artist selection, cultural programming, and creative-event lineups
;; Governance token holders vote on proposals to shape the creative direction of the DAO

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

(define-constant ERR-NOT-AUTHORIZED        (err u100))
(define-constant ERR-ALREADY-MEMBER        (err u101))
(define-constant ERR-NOT-MEMBER            (err u102))
(define-constant ERR-PROPOSAL-NOT-FOUND    (err u103))
(define-constant ERR-PROPOSAL-EXPIRED      (err u104))
(define-constant ERR-PROPOSAL-ACTIVE       (err u105))
(define-constant ERR-ALREADY-VOTED         (err u106))
(define-constant ERR-INSUFFICIENT-WEIGHT   (err u107))
(define-constant ERR-INVALID-PARAMETERS    (err u108))
(define-constant ERR-PROPOSAL-NOT-PASSED   (err u109))
(define-constant ERR-ALREADY-EXECUTED      (err u110))
(define-constant ERR-QUORUM-NOT-MET        (err u111))
(define-constant ERR-ZERO-AMOUNT           (err u112))
(define-constant ERR-NOMINATION-NOT-FOUND  (err u113))
(define-constant ERR-ALREADY-NOMINATED     (err u114))
(define-constant ERR-NOT-ENOUGH-TOKENS     (err u115))

;; Proposal types
(define-constant PROPOSAL-TYPE-ARTIST      u1)  ;; Add/feature an artist
(define-constant PROPOSAL-TYPE-EVENT       u2)  ;; Schedule a creative event
(define-constant PROPOSAL-TYPE-PROGRAM     u3)  ;; Cultural programming slot
(define-constant PROPOSAL-TYPE-REMOVAL     u4)  ;; Remove an artist / cancel event
(define-constant PROPOSAL-TYPE-PARAMETER   u5)  ;; Change a DAO parameter

;; Proposal statuses
(define-constant STATUS-ACTIVE    u1)
(define-constant STATUS-PASSED    u2)
(define-constant STATUS-FAILED    u3)
(define-constant STATUS-EXECUTED  u4)
(define-constant STATUS-CANCELLED u5)

;; Voting options
(define-constant VOTE-YES     u1)
(define-constant VOTE-NO      u2)
(define-constant VOTE-ABSTAIN u3)

;; Default governance parameters (can be changed via PROPOSAL-TYPE-PARAMETER)
(define-constant DEFAULT-VOTING-PERIOD     u1440)        ;; ~10 days at ~144 blocks/day
(define-constant DEFAULT-QUORUM-BPS        u1000)        ;; 10% of total supply (basis points)
(define-constant DEFAULT-APPROVAL-BPS      u5001)        ;; >50% of votes cast
(define-constant DEFAULT-PROPOSAL-DEPOSIT  u100000000)   ;; 100 curation tokens (6 decimals)
(define-constant INITIAL-SUPPLY            u1000000000000) ;; 1,000,000 tokens (6 decimals)

;; ============================================================
;; DATA VARS
;; ============================================================

(define-data-var total-supply         uint INITIAL-SUPPLY)
(define-data-var proposal-counter     uint u0)
(define-data-var nomination-counter   uint u0)
(define-data-var voting-period        uint DEFAULT-VOTING-PERIOD)
(define-data-var quorum-bps           uint DEFAULT-QUORUM-BPS)
(define-data-var approval-bps         uint DEFAULT-APPROVAL-BPS)
(define-data-var proposal-deposit     uint DEFAULT-PROPOSAL-DEPOSIT)
(define-data-var treasury-balance     uint u0)
(define-data-var dao-initialized      bool false)

;; ============================================================
;; FUNGIBLE TOKEN - Curation Weight Token (CWT)
;; ============================================================

(define-fungible-token curation-weight-token INITIAL-SUPPLY)

;; ============================================================
;; MAPS
;; ============================================================

;; Member registry
(define-map members
  principal
  {
    joined-at:       uint,
    token-balance:   uint,
    proposals-made:  uint,
    votes-cast:      uint,
    reputation:      uint  ;; earned through participation
  }
)

;; Proposals
(define-map proposals
  uint  ;; proposal-id
  {
    proposer:        principal,
    proposal-type:   uint,
    title:           (string-ascii 128),
    description:     (string-ascii 512),
    metadata-uri:    (string-ascii 256),  ;; IPFS / Arweave link to full details
    target-subject:  (string-ascii 128),  ;; artist name, event name, program name
    start-block:     uint,
    end-block:       uint,
    status:          uint,
    yes-votes:       uint,
    no-votes:        uint,
    abstain-votes:   uint,
    deposit-amount:  uint,
    executed-at:     uint
  }
)

;; Vote records - prevent double voting
(define-map votes
  { proposal-id: uint, voter: principal }
  {
    vote-option:  uint,
    vote-weight:  uint,
    voted-at:     uint
  }
)

;; Artist / event nominations (pre-proposal curation pipeline)
(define-map nominations
  uint  ;; nomination-id
  {
    nominator:      principal,
    subject-name:   (string-ascii 128),
    subject-type:   uint,   ;; 1=artist, 2=event, 3=program
    description:    (string-ascii 512),
    metadata-uri:   (string-ascii 256),
    endorsements:   uint,
    nominated-at:   uint,
    promoted:       bool   ;; true once a formal proposal is created from this
  }
)

;; Endorsements on nominations
(define-map nomination-endorsements
  { nomination-id: uint, endorser: principal }
  { endorsed-at: uint }
)

;; Featured artists approved by DAO
(define-map featured-artists
  (string-ascii 128)  ;; artist name / identifier
  {
    approved-at:    uint,
    proposal-id:    uint,
    metadata-uri:   (string-ascii 256),
    active:         bool
  }
)

;; Approved events
(define-map approved-events
  (string-ascii 128)  ;; event name / identifier
  {
    approved-at:    uint,
    proposal-id:    uint,
    metadata-uri:   (string-ascii 256),
    active:         bool
  }
)

;; Approved programs
(define-map approved-programs
  (string-ascii 128)  ;; program name / identifier
  {
    approved-at:    uint,
    proposal-id:    uint,
    metadata-uri:   (string-ascii 256),
    active:         bool
  }
)

;; ============================================================
;; PRIVATE HELPERS
;; ============================================================

(define-private (is-member (addr principal))
  (is-some (map-get? members addr))
)

(define-private (get-vote-weight (addr principal))
  (ft-get-balance curation-weight-token addr)
)

(define-private (bps-of (amount uint) (bps uint))
  (/ (* amount bps) u10000)
)

(define-private (register-member-if-new (addr principal))
  (if (is-none (map-get? members addr))
    (map-set members addr {
      joined-at:       stacks-block-height,
      token-balance:   u0,
      proposals-made:  u0,
      votes-cast:      u0,
      reputation:      u0
    })
    true
  )
)

(define-private (increment-member-proposals (addr principal))
  (match (map-get? members addr)
    member (map-set members addr (merge member { proposals-made: (+ (get proposals-made member) u1) }))
    false
  )
)

(define-private (increment-member-votes (addr principal))
  (match (map-get? members addr)
    member (map-set members addr (merge member { votes-cast: (+ (get votes-cast member) u1) }))
    false
  )
)

(define-private (add-reputation (addr principal) (points uint))
  (match (map-get? members addr)
    member (map-set members addr (merge member { reputation: (+ (get reputation member) points) }))
    false
  )
)

;; ============================================================
;; INITIALIZATION
;; ============================================================

(define-public (initialize)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (not (var-get dao-initialized)) ERR-ALREADY-MEMBER)
    ;; Mint entire supply to contract owner for initial distribution
    (try! (ft-mint? curation-weight-token INITIAL-SUPPLY CONTRACT-OWNER))
    (map-set members CONTRACT-OWNER {
      joined-at:       stacks-block-height,
      token-balance:   INITIAL-SUPPLY,
      proposals-made:  u0,
      votes-cast:      u0,
      reputation:      u100
    })
    (var-set dao-initialized true)
    (ok true)
  )
)

;; ============================================================
;; TOKEN OPERATIONS
;; ============================================================

;; Transfer curation weight tokens between members
(define-public (transfer-tokens (amount uint) (recipient principal))
  (begin
    (asserts! (> amount u0) ERR-ZERO-AMOUNT)
    (asserts! (is-member tx-sender) ERR-NOT-MEMBER)
    (register-member-if-new recipient)
    (try! (ft-transfer? curation-weight-token amount tx-sender recipient))
    (ok true)
  )
)

;; Delegate tokens to boost a member's curation weight (non-custodial endorsement)
;; Tokens actually transfer - recipient gains weight, sender loses
(define-public (delegate-weight (amount uint) (delegate principal))
  (begin
    (asserts! (> amount u0) ERR-ZERO-AMOUNT)
    (asserts! (is-member tx-sender) ERR-NOT-MEMBER)
    (asserts! (not (is-eq tx-sender delegate)) ERR-INVALID-PARAMETERS)
    (register-member-if-new delegate)
    (try! (ft-transfer? curation-weight-token amount tx-sender delegate))
    (add-reputation delegate u5)
    (ok true)
  )
)

;; ============================================================
;; NOMINATIONS
;; ============================================================

;; Nominate an artist, event, or program for community consideration
(define-public (nominate
    (subject-name  (string-ascii 128))
    (subject-type  uint)
    (description   (string-ascii 512))
    (metadata-uri  (string-ascii 256)))
  (let (
    (nomination-id (+ (var-get nomination-counter) u1))
  )
    (asserts! (is-member tx-sender) ERR-NOT-MEMBER)
    (asserts! (or (is-eq subject-type u1)
                  (or (is-eq subject-type u2) (is-eq subject-type u3)))
              ERR-INVALID-PARAMETERS)
    (var-set nomination-counter nomination-id)
    (map-set nominations nomination-id {
      nominator:    tx-sender,
      subject-name: subject-name,
      subject-type: subject-type,
      description:  description,
      metadata-uri: metadata-uri,
      endorsements: u0,
      nominated-at: stacks-block-height,
      promoted:     false
    })
    (add-reputation tx-sender u2)
    (ok nomination-id)
  )
)

;; Endorse a nomination to signal community interest before a formal proposal
(define-public (endorse-nomination (nomination-id uint))
  (let (
    (nomination (unwrap! (map-get? nominations nomination-id) ERR-NOMINATION-NOT-FOUND))
    (endorsement-key { nomination-id: nomination-id, endorser: tx-sender })
  )
    (asserts! (is-member tx-sender) ERR-NOT-MEMBER)
    (asserts! (is-none (map-get? nomination-endorsements endorsement-key)) ERR-ALREADY-NOMINATED)
    (asserts! (not (get promoted nomination)) ERR-PROPOSAL-ACTIVE)
    (map-set nomination-endorsements endorsement-key { endorsed-at: stacks-block-height })
    (map-set nominations nomination-id
      (merge nomination { endorsements: (+ (get endorsements nomination) u1) }))
    (add-reputation tx-sender u1)
    (ok true)
  )
)

;; ============================================================
;; PROPOSALS
;; ============================================================

;; Create a new governance proposal
(define-public (create-proposal
    (proposal-type   uint)
    (title           (string-ascii 128))
    (description     (string-ascii 512))
    (metadata-uri    (string-ascii 256))
    (target-subject  (string-ascii 128)))
  (let (
    (proposal-id   (+ (var-get proposal-counter) u1))
    (deposit       (var-get proposal-deposit))
    (period        (var-get voting-period))
    (sender-weight (get-vote-weight tx-sender))
  )
    (asserts! (is-member tx-sender) ERR-NOT-MEMBER)
    (asserts! (>= sender-weight deposit) ERR-INSUFFICIENT-WEIGHT)
    (asserts! (or (is-eq proposal-type PROPOSAL-TYPE-ARTIST)
              (or (is-eq proposal-type PROPOSAL-TYPE-EVENT)
              (or (is-eq proposal-type PROPOSAL-TYPE-PROGRAM)
              (or (is-eq proposal-type PROPOSAL-TYPE-REMOVAL)
                  (is-eq proposal-type PROPOSAL-TYPE-PARAMETER)))))
              ERR-INVALID-PARAMETERS)
    ;; Lock the deposit into the contract (send to treasury)
    (try! (ft-transfer? curation-weight-token deposit tx-sender (as-contract tx-sender)))
    (var-set treasury-balance (+ (var-get treasury-balance) deposit))
    (var-set proposal-counter proposal-id)
    (map-set proposals proposal-id {
      proposer:        tx-sender,
      proposal-type:   proposal-type,
      title:           title,
      description:     description,
      metadata-uri:    metadata-uri,
      target-subject:  target-subject,
      start-block:     stacks-block-height,
      end-block:       (+ stacks-block-height period),
      status:          STATUS-ACTIVE,
      yes-votes:       u0,
      no-votes:        u0,
      abstain-votes:   u0,
      deposit-amount:  deposit,
      executed-at:     u0
    })
    (increment-member-proposals tx-sender)
    (add-reputation tx-sender u10)
    (ok proposal-id)
  )
)

;; Create a proposal from an existing nomination (promotes nomination to formal vote)
(define-public (promote-nomination
    (nomination-id  uint)
    (title          (string-ascii 128))
    (metadata-uri   (string-ascii 256)))
  (let (
    (nomination  (unwrap! (map-get? nominations nomination-id) ERR-NOMINATION-NOT-FOUND))
    (subj-type   (get subject-type nomination))
    (prop-type   (if (is-eq subj-type u1)
                   PROPOSAL-TYPE-ARTIST
                   (if (is-eq subj-type u2) PROPOSAL-TYPE-EVENT PROPOSAL-TYPE-PROGRAM)))
    (proposal-id (+ (var-get proposal-counter) u1))
    (deposit     (var-get proposal-deposit))
    (period      (var-get voting-period))
    (sender-weight (get-vote-weight tx-sender))
  )
    (asserts! (is-member tx-sender) ERR-NOT-MEMBER)
    (asserts! (not (get promoted nomination)) ERR-ALREADY-NOMINATED)
    (asserts! (>= sender-weight deposit) ERR-INSUFFICIENT-WEIGHT)
    (try! (ft-transfer? curation-weight-token deposit tx-sender (as-contract tx-sender)))
    (var-set treasury-balance (+ (var-get treasury-balance) deposit))
    (var-set proposal-counter proposal-id)
    (map-set proposals proposal-id {
      proposer:        tx-sender,
      proposal-type:   prop-type,
      title:           title,
      description:     (get description nomination),
      metadata-uri:    metadata-uri,
      target-subject:  (get subject-name nomination),
      start-block:     stacks-block-height,
      end-block:       (+ stacks-block-height period),
      status:          STATUS-ACTIVE,
      yes-votes:       u0,
      no-votes:        u0,
      abstain-votes:   u0,
      deposit-amount:  deposit,
      executed-at:     u0
    })
    ;; Mark nomination as promoted
    (map-set nominations nomination-id (merge nomination { promoted: true }))
    (increment-member-proposals tx-sender)
    (add-reputation tx-sender u15)
    (ok proposal-id)
  )
)

;; ============================================================
;; VOTING
;; ============================================================

;; Cast a weighted vote on an active proposal
(define-public (cast-vote (proposal-id uint) (vote-option uint))
  (let (
    (proposal  (unwrap! (map-get? proposals proposal-id) ERR-PROPOSAL-NOT-FOUND))
    (vote-key  { proposal-id: proposal-id, voter: tx-sender })
    (weight    (get-vote-weight tx-sender))
  )
    (asserts! (is-member tx-sender) ERR-NOT-MEMBER)
    (asserts! (is-eq (get status proposal) STATUS-ACTIVE) ERR-PROPOSAL-EXPIRED)
    (asserts! (<= stacks-block-height (get end-block proposal)) ERR-PROPOSAL-EXPIRED)
    (asserts! (is-none (map-get? votes vote-key)) ERR-ALREADY-VOTED)
    (asserts! (> weight u0) ERR-INSUFFICIENT-WEIGHT)
    (asserts! (or (is-eq vote-option VOTE-YES)
              (or (is-eq vote-option VOTE-NO)
                  (is-eq vote-option VOTE-ABSTAIN)))
              ERR-INVALID-PARAMETERS)
    ;; Record vote
    (map-set votes vote-key {
      vote-option: vote-option,
      vote-weight: weight,
      voted-at:    stacks-block-height
    })
    ;; Tally vote weight into proposal
    (map-set proposals proposal-id
      (if (is-eq vote-option VOTE-YES)
        (merge proposal { yes-votes: (+ (get yes-votes proposal) weight) })
        (if (is-eq vote-option VOTE-NO)
          (merge proposal { no-votes: (+ (get no-votes proposal) weight) })
          (merge proposal { abstain-votes: (+ (get abstain-votes proposal) weight) })
        )
      )
    )
    (increment-member-votes tx-sender)
    (add-reputation tx-sender u3)
    (ok true)
  )
)

;; ============================================================
;; PROPOSAL FINALIZATION
;; ============================================================

;; Finalize a proposal once its voting period has ended
(define-public (finalize-proposal (proposal-id uint))
  (let (
    (proposal     (unwrap! (map-get? proposals proposal-id) ERR-PROPOSAL-NOT-FOUND))
    (total-sup    (var-get total-supply))
    (yes-w        (get yes-votes proposal))
    (no-w         (get no-votes proposal))
    (quorum-req   (bps-of total-sup (var-get quorum-bps)))
    (approval-req (var-get approval-bps))
  )
    (asserts! (is-eq (get status proposal) STATUS-ACTIVE) ERR-PROPOSAL-EXPIRED)
    (asserts! (> stacks-block-height (get end-block proposal)) ERR-PROPOSAL-ACTIVE)
    ;; Quorum: yes + no votes must meet threshold (abstains excluded)
    (asserts! (>= (+ yes-w no-w) quorum-req) ERR-QUORUM-NOT-MET)
    (let (
      (decisive-total (+ yes-w no-w))
      ;; passed when yes share of (yes+no) exceeds approval-bps threshold
      (passed (> (bps-of decisive-total approval-req) no-w))
    )
      (map-set proposals proposal-id
        (merge proposal { status: (if passed STATUS-PASSED STATUS-FAILED) }))
      ;; Refund deposit if passed; keep in treasury if failed
      (if passed
        (begin
          (try! (as-contract
            (ft-transfer? curation-weight-token
              (get deposit-amount proposal)
              (as-contract tx-sender)
              (get proposer proposal))))
          (var-set treasury-balance
            (- (var-get treasury-balance) (get deposit-amount proposal)))
          (add-reputation (get proposer proposal) u20)
        )
        false
      )
      (ok passed)
    )
  )
)

;; Execute a passed artist / event / program / removal proposal - records outcome on-chain
(define-public (execute-proposal (proposal-id uint))
  (let (
    (proposal (unwrap! (map-get? proposals proposal-id) ERR-PROPOSAL-NOT-FOUND))
    (ptype    (get proposal-type proposal))
    (subject  (get target-subject proposal))
    (uri      (get metadata-uri proposal))
  )
    (asserts! (is-eq (get status proposal) STATUS-PASSED) ERR-PROPOSAL-NOT-PASSED)
    (asserts! (is-eq (get executed-at proposal) u0) ERR-ALREADY-EXECUTED)
    (asserts! (not (is-eq ptype PROPOSAL-TYPE-PARAMETER)) ERR-INVALID-PARAMETERS)
    ;; Apply the outcome based on proposal type
    (if (is-eq ptype PROPOSAL-TYPE-ARTIST)
      (map-set featured-artists subject {
        approved-at:  stacks-block-height,
        proposal-id:  proposal-id,
        metadata-uri: uri,
        active:       true
      })
      (if (is-eq ptype PROPOSAL-TYPE-EVENT)
        (map-set approved-events subject {
          approved-at:  stacks-block-height,
          proposal-id:  proposal-id,
          metadata-uri: uri,
          active:       true
        })
        (if (is-eq ptype PROPOSAL-TYPE-PROGRAM)
          (map-set approved-programs subject {
            approved-at:  stacks-block-height,
            proposal-id:  proposal-id,
            metadata-uri: uri,
            active:       true
          })
          ;; PROPOSAL-TYPE-REMOVAL - deactivate all matching entries
          (begin
            (match (map-get? featured-artists subject)
              artist  (map-set featured-artists subject (merge artist { active: false }))
              false
            )
            (match (map-get? approved-events subject)
              event   (map-set approved-events subject (merge event { active: false }))
              false
            )
            (match (map-get? approved-programs subject)
              program (map-set approved-programs subject (merge program { active: false }))
              false
            )
          )
        )
      )
    )
    ;; Mark proposal as executed
    (map-set proposals proposal-id
      (merge proposal { status: STATUS-EXECUTED, executed-at: stacks-block-height }))
    (add-reputation (get proposer proposal) u5)
    (ok true)
  )
)

;; Execute a passed parameter-change proposal
(define-public (execute-parameter-proposal
    (proposal-id          uint)
    (new-voting-period    uint)
    (new-quorum-bps       uint)
    (new-approval-bps     uint)
    (new-proposal-deposit uint))
  (let (
    (proposal (unwrap! (map-get? proposals proposal-id) ERR-PROPOSAL-NOT-FOUND))
  )
    (asserts! (is-eq (get proposal-type proposal) PROPOSAL-TYPE-PARAMETER) ERR-INVALID-PARAMETERS)
    (asserts! (is-eq (get status proposal) STATUS-PASSED) ERR-PROPOSAL-NOT-PASSED)
    (asserts! (is-eq (get executed-at proposal) u0) ERR-ALREADY-EXECUTED)
    ;; Validate parameter ranges
    ;; voting period: 1 day (144 blocks) to 100 days (14400 blocks)
    (asserts! (and (>= new-voting-period u144) (<= new-voting-period u14400)) ERR-INVALID-PARAMETERS)
    ;; quorum: 1% to 50%
    (asserts! (and (>= new-quorum-bps u100) (<= new-quorum-bps u5000)) ERR-INVALID-PARAMETERS)
    ;; approval: strictly over 50% up to 100%
    (asserts! (and (>= new-approval-bps u5001) (<= new-approval-bps u10000)) ERR-INVALID-PARAMETERS)
    (asserts! (> new-proposal-deposit u0) ERR-ZERO-AMOUNT)
    (var-set voting-period new-voting-period)
    (var-set quorum-bps new-quorum-bps)
    (var-set approval-bps new-approval-bps)
    (var-set proposal-deposit new-proposal-deposit)
    (map-set proposals proposal-id
      (merge proposal { status: STATUS-EXECUTED, executed-at: stacks-block-height }))
    (ok true)
  )
)

;; ============================================================
;; ADMIN / EMERGENCY
;; ============================================================

;; Contract owner can cancel an active proposal in extreme circumstances
(define-public (cancel-proposal (proposal-id uint))
  (let (
    (proposal (unwrap! (map-get? proposals proposal-id) ERR-PROPOSAL-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status proposal) STATUS-ACTIVE) ERR-PROPOSAL-EXPIRED)
    (map-set proposals proposal-id (merge proposal { status: STATUS-CANCELLED }))
    ;; Refund deposit to proposer
    (try! (as-contract
      (ft-transfer? curation-weight-token
        (get deposit-amount proposal)
        (as-contract tx-sender)
        (get proposer proposal))))
    (var-set treasury-balance (- (var-get treasury-balance) (get deposit-amount proposal)))
    (ok true)
  )
)

;; Distribute treasury tokens (e.g., to fund cultural events or artist grants)
(define-public (distribute-treasury (amount uint) (recipient principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> amount u0) ERR-ZERO-AMOUNT)
    (asserts! (<= amount (var-get treasury-balance)) ERR-NOT-ENOUGH-TOKENS)
    (try! (as-contract
      (ft-transfer? curation-weight-token amount (as-contract tx-sender) recipient)))
    (var-set treasury-balance (- (var-get treasury-balance) amount))
    (ok true)
  )
)

;; ============================================================
;; READ-ONLY FUNCTIONS
;; ============================================================

(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals proposal-id)
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

(define-read-only (get-member (addr principal))
  (map-get? members addr)
)

(define-read-only (get-nomination (nomination-id uint))
  (map-get? nominations nomination-id)
)

(define-read-only (has-endorsed (nomination-id uint) (addr principal))
  (is-some (map-get? nomination-endorsements { nomination-id: nomination-id, endorser: addr }))
)

(define-read-only (get-featured-artist (name (string-ascii 128)))
  (map-get? featured-artists name)
)

(define-read-only (get-approved-event (name (string-ascii 128)))
  (map-get? approved-events name)
)

(define-read-only (get-approved-program (name (string-ascii 128)))
  (map-get? approved-programs name)
)

(define-read-only (get-curation-weight (addr principal))
  (ft-get-balance curation-weight-token addr)
)

(define-read-only (get-dao-params)
  {
    voting-period:    (var-get voting-period),
    quorum-bps:       (var-get quorum-bps),
    approval-bps:     (var-get approval-bps),
    proposal-deposit: (var-get proposal-deposit),
    treasury-balance: (var-get treasury-balance),
    total-supply:     (var-get total-supply),
    proposal-count:   (var-get proposal-counter),
    nomination-count: (var-get nomination-counter)
  }
)

(define-read-only (get-proposal-result (proposal-id uint))
  (match (map-get? proposals proposal-id)
    proposal
      (let (
        (yes-w     (get yes-votes proposal))
        (no-w      (get no-votes proposal))
        (abstain-w (get abstain-votes proposal))
        (total-cast (+ yes-w (+ no-w abstain-w)))
      )
        (ok {
          yes-votes:     yes-w,
          no-votes:      no-w,
          abstain-votes: abstain-w,
          total-cast:    total-cast,
          yes-pct:       (if (> total-cast u0) (/ (* yes-w u10000) total-cast) u0),
          no-pct:        (if (> total-cast u0) (/ (* no-w  u10000) total-cast) u0),
          status:        (get status proposal)
        })
      )
    ERR-PROPOSAL-NOT-FOUND
  )
)

(define-read-only (is-proposal-active (proposal-id uint))
  (match (map-get? proposals proposal-id)
    proposal (and
      (is-eq (get status proposal) STATUS-ACTIVE)
      (<= stacks-block-height (get end-block proposal)))
    false
  )
)

(define-read-only (quorum-met (proposal-id uint))
  (match (map-get? proposals proposal-id)
    proposal
      (let (
        (yes-w      (get yes-votes proposal))
        (no-w       (get no-votes proposal))
        (quorum-req (bps-of (var-get total-supply) (var-get quorum-bps)))
      )
        (>= (+ yes-w no-w) quorum-req)
      )
    false
  )
)
