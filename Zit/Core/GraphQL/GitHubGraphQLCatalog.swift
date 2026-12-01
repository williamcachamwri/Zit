import Foundation

nonisolated enum GitHubGraphQLCatalog {
    static let userProfileQuery = """
    query UserProfile($login: String!) {
      user(login: $login) {
        id
        login
        name
        pronouns
        avatarUrl(size: 256)
        bio
        company
        location
        websiteUrl
        email
        isDeveloperProgramMember
        isEmployee
        isBountyHunter
        isCampusExpert
        isGitHubStar
        isViewer
        viewerIsFollowing
        followers { totalCount }
        following { totalCount }
        repositories(ownerAffiliations: [OWNER]) { totalCount }
        starredRepositories { totalCount }
        organizations { totalCount }
        sponsorshipsAsSponsor { totalCount }
        status {
          emoji
          emojiHTML
          message
          indicatesLimitedAvailability
        }
        twitterUsername
        socialAccounts(first: 20) {
          nodes {
            provider
            displayName
            url
          }
        }
        pinnedItems(first: 6, types: [REPOSITORY]) {
          nodes {
            ... on Repository {
              id
              databaseId
              name
              description
              stargazerCount
              forkCount
              watchers { totalCount }
              issues(states: OPEN) { totalCount }
              pullRequests(states: OPEN) { totalCount }
              isPrivate
              isFork
              isArchived
              forkingAllowed
              isEmpty
              hasIssuesEnabled
              viewerPermission
              viewerCanAdminister
              viewerHasStarred
              homepageUrl
              openGraphImageUrl
              updatedAt
              defaultBranchRef { name }
              primaryLanguage { name color }
              owner { __typename login avatarUrl(size: 128) }
            }
          }
        }
        contributionsCollection {
          contributionCalendar {
            totalContributions
            weeks {
              contributionDays {
                date
                contributionCount
                contributionLevel
              }
            }
          }
        }
      }
    }
    """

    /// Exact `RepoFragment` permissions & fork existence fields from `GraphQLDotcom.framework`!
    static let repositoryOverviewQuery = """
    query RepositoryOverview($owner: String!, $name: String!) {
      repository(owner: $owner, name: $name) {
        id
        databaseId
        name
        description
        stargazerCount
        forkCount
        watchers { totalCount }
        issues(states: OPEN) { totalCount }
        pullRequests(states: OPEN) { totalCount }
        forks(first: 1, affiliations: [OWNER]) {
          nodes {
            nameWithOwner
          }
        }
        releases(first: 1, orderBy: { field: CREATED_AT, direction: DESC }) {
          totalCount
          nodes {
            id
            tagName
            name
            description
            descriptionHTML
            publishedAt
            isPrerelease
            isDraft
            isLatest
            url
            author { login avatarUrl(size: 96) }
            reactionGroups { content viewerHasReacted reactors { totalCount } }
          }
        }
        isPrivate
        isFork
        isArchived
        isEmpty
        forkingAllowed
        hasIssuesEnabled
        hasProjectsEnabled
        hasDiscussionsEnabled
        viewerPermission
        viewerCanAdminister
        viewerHasStarred
        viewerSubscription
        homepageUrl
        openGraphImageUrl
        updatedAt
        licenseInfo { spdxId name }
        parent {
          nameWithOwner
          forks(first: 1, affiliations: [OWNER]) {
            nodes {
              nameWithOwner
            }
          }
        }
        primaryLanguage { name color }
        owner { __typename login avatarUrl(size: 128) }
        defaultBranchRef {
          name
          target {
            ... on Commit {
              history { totalCount }
            }
          }
        }
      }
    }
    """

    /// GraphQL Pull Request search with REAL `statusCheckRollup.state` and `reviewDecision`!
    /// Eliminates the fake green `✓ Checks` bug on failed PRs (`media_1796124170689_77b0f8a6.jpg` vs `photo_2_2026-11-30_22-33-50.jpg`).
    static let searchPullRequestsRichQuery = """
    query SearchPullRequestsRich($query: String!, $first: Int!) {
      search(type: ISSUE, query: $query, first: $first) {
        nodes {
          ... on PullRequest {
            id
            number
            title
            state
            isDraft
            body
            bodyHTML
            createdAt
            updatedAt
            mergedAt
            baseRefName
            headRefName
            reviewDecision
            mergeStateStatus
            authorAssociation
            changedFiles
            additions
            deletions
            totalCommentsCount
            author { login avatarUrl(size: 96) }
            headRepositoryOwner { login }
            repository {
              name
              openGraphImageUrl
              owner { __typename login avatarUrl(size: 96) }
            }
            labels(first: 12) {
              nodes { id name color }
            }
            reactionGroups {
              content
              viewerHasReacted
              reactors { totalCount }
            }
            commits(last: 1) {
              totalCount
              nodes {
                commit {
                  statusCheckRollup {
                    state
                  }
                }
              }
            }
          }
        }
      }
    }
    """

    static let viewerFeedReleasesQuery = """
    query ViewerFeedReleases {
      viewer {
        starredRepositories(first: 35, orderBy: { field: STARRED_AT, direction: DESC }) {
          nodes {
            id
            databaseId
            name
            description
            stargazerCount
            forkCount
            isPrivate
            isFork
            isArchived
            viewerHasStarred
            openGraphImageUrl
            updatedAt
            defaultBranchRef { name }
            primaryLanguage { name color }
            owner { __typename login avatarUrl(size: 128) }
            releases(first: 1, orderBy: { field: CREATED_AT, direction: DESC }) {
              totalCount
              nodes {
                id
                tagName
                name
                description
                descriptionHTML
                publishedAt
                isPrerelease
                isDraft
                isLatest
                url
                author { login avatarUrl(size: 96) }
                reactionGroups { content viewerHasReacted reactors { totalCount } }
              }
            }
          }
        }
        topRepositories(first: 15, orderBy: { field: PUSHED_AT, direction: DESC }) {
          nodes {
            id
            databaseId
            name
            description
            stargazerCount
            forkCount
            isPrivate
            isFork
            isArchived
            viewerHasStarred
            openGraphImageUrl
            updatedAt
            defaultBranchRef { name }
            primaryLanguage { name color }
            owner { __typename login avatarUrl(size: 128) }
            releases(first: 1, orderBy: { field: CREATED_AT, direction: DESC }) {
              totalCount
              nodes {
                id
                tagName
                name
                description
                descriptionHTML
                publishedAt
                isPrerelease
                isDraft
                isLatest
                url
                author { login avatarUrl(size: 96) }
                reactionGroups { content viewerHasReacted reactors { totalCount } }
              }
            }
          }
        }
      }
    }
    """

    static let searchRepositoriesFeedQuery = """
    query SearchRepositoriesFeed($query: String!, $first: Int!) {
      search(type: REPOSITORY, query: $query, first: $first) {
        nodes {
          ... on Repository {
            id
            databaseId
            name
            description
            stargazerCount
            forkCount
            isPrivate
            isFork
            isArchived
            viewerHasStarred
            openGraphImageUrl
            updatedAt
            defaultBranchRef { name }
            primaryLanguage { name color }
            owner { __typename login avatarUrl(size: 128) }
          }
        }
      }
    }
    """

    /// Full GraphQL Issue & PullRequest Detail + `closingIssuesReferences` + `closedByPullRequestsReferences`
    /// + `bodyHTML` + `reviews` + `reviewRequests` + `reviewThreads` + `files.viewerViewedState`
    /// + cursor-paginated `timelineItems(last: 15)` (`Load N more items` parity with `GitHub.app`!).
    static let issueOrPullRequestDetailQuery = """
    query IssueOrPullRequestDetail($owner: String!, $name: String!, $number: Int!) {
      repository(owner: $owner, name: $name) {
        viewerPermission
        mergeCommitAllowed
        squashMergeAllowed
        rebaseMergeAllowed
        owner { __typename login avatarUrl(size: 96) }
        issueOrPullRequest(number: $number) {
          __typename
          ... on Issue {
            id
            number
            title
            state
            stateReason
            body
            bodyHTML
            createdAt
            updatedAt
            lastEditedAt
            locked
            viewerSubscription
            viewerCanUpdate
            authorAssociation
            author { login avatarUrl(size: 96) }
            assignees(first: 15) { nodes { login avatarUrl(size: 96) } }
            milestone { title }
            labels(first: 25) { nodes { id name color } }
            comments { totalCount }
            reactionGroups { content viewerHasReacted reactors { totalCount } }
            closedByPullRequestsReferences(includeClosedPrs: true, first: 10) {
              nodes {
                number
                title
                state
                isDraft
                merged
                repository { name owner { login } }
              }
            }
            timelineItems(last: 1, itemTypes: [
              ISSUE_COMMENT,
              RENAMED_TITLE_EVENT,
              LABELED_EVENT,
              UNLABELED_EVENT,
              ASSIGNED_EVENT,
              UNASSIGNED_EVENT,
              CROSS_REFERENCED_EVENT,
              CONNECTED_EVENT,
              DISCONNECTED_EVENT,
              REFERENCED_EVENT,
              CLOSED_EVENT,
              REOPENED_EVENT
            ]) {
              totalCount
              pageInfo { hasPreviousPage startCursor }
              nodes {
                __typename
                ... on IssueComment {
                  id
                  databaseId
                  body
                  bodyHTML
                  createdAt
                  lastEditedAt
                  authorAssociation
                  viewerCanUpdate
                  viewerCanDelete
                  author { login avatarUrl(size: 96) }
                  reactionGroups { content viewerHasReacted reactors { totalCount } }
                }
                ... on RenamedTitleEvent {
                  id
                  previousTitle
                  currentTitle
                  createdAt
                  actor { login }
                }
                ... on LabeledEvent {
                  id
                  createdAt
                  actor { login }
                  label { id name color }
                }
                ... on UnlabeledEvent {
                  id
                  createdAt
                  actor { login }
                  label { id name color }
                }
                ... on AssignedEvent {
                  id
                  createdAt
                  actor { login }
                  assignee { ... on User { login } ... on Bot { login } }
                }
                ... on UnassignedEvent {
                  id
                  createdAt
                  actor { login }
                  assignee { ... on User { login } ... on Bot { login } }
                }
                ... on CrossReferencedEvent {
                  id
                  createdAt
                  willCloseTarget
                  actor { login }
                  source {
                    __typename
                    ... on Issue {
                      number
                      title
                      state
                      stateReason
                      repository { name owner { login } }
                    }
                    ... on PullRequest {
                      number
                      title
                      state
                      isDraft
                      merged
                      repository { name owner { login } }
                    }
                  }
                }
                ... on ConnectedEvent {
                  id
                  createdAt
                  actor { login }
                  subject {
                    __typename
                    ... on Issue {
                      number title state stateReason repository { name owner { login } }
                    }
                    ... on PullRequest {
                      number title state isDraft merged repository { name owner { login } }
                    }
                  }
                }
                ... on DisconnectedEvent {
                  id
                  createdAt
                  actor { login }
                  subject {
                    __typename
                    ... on Issue {
                      number title state stateReason repository { name owner { login } }
                    }
                    ... on PullRequest {
                      number title state isDraft merged repository { name owner { login } }
                    }
                  }
                }
                ... on ReferencedEvent {
                  id
                  createdAt
                  actor { login }
                  commit { oid abbreviatedOid messageHeadline }
                  commitRepository { name owner { login } }
                }
                ... on ClosedEvent {
                  id
                  createdAt
                  actor { login }
                }
                ... on ReopenedEvent {
                  id
                  createdAt
                  actor { login }
                }
              }
            }
          }
          ... on PullRequest {
            id
            number
            title
            state
            isDraft
            merged
            mergedAt
            body
            bodyHTML
            baseRefName
            headRefName
            headRefOid
            createdAt
            updatedAt
            lastEditedAt
            locked
            viewerSubscription
            changedFiles
            additions
            deletions
            totalCommentsCount
            reviewDecision
            mergeStateStatus
            mergeable
            viewerCanUpdate
            viewerCanMergeAsAdmin
            authorAssociation
            author { login avatarUrl(size: 96) }
            headRepositoryOwner { login }
            assignees(first: 15) { nodes { login avatarUrl(size: 96) } }
            milestone { title }
            labels(first: 25) { nodes { id name color } }
            files(first: 100) {
              nodes {
                path
                viewerViewedState
              }
            }
            reviewRequests(first: 15) {
              nodes {
                requestedReviewer {
                  __typename
                  ... on User { login avatarUrl(size: 96) }
                  ... on Team { name slug avatarUrl(size: 96) }
                  ... on Bot { login avatarUrl(size: 96) }
                }
              }
            }
            latestOpinionatedReviews(first: 15) {
              nodes {
                state
                submittedAt
                authorAssociation
                author { login avatarUrl(size: 96) }
              }
            }
            reviews(last: 20) {
              nodes {
                state
                submittedAt
                authorAssociation
                author { login avatarUrl(size: 96) }
              }
            }
            reviewThreads(first: 30) {
              nodes {
                id
                isResolved
                isOutdated
                path
                line
                comments(first: 15) {
                  nodes {
                    id
                    databaseId
                    body
                    bodyHTML
                    diffHunk
                    createdAt
                    lastEditedAt
                    authorAssociation
                    viewerCanUpdate
                    viewerCanDelete
                    author { login avatarUrl(size: 96) }
                    reactionGroups { content viewerHasReacted reactors { totalCount } }
                  }
                }
              }
            }
            reactionGroups { content viewerHasReacted reactors { totalCount } }
            closingIssuesReferences(first: 10) {
              nodes {
                number
                title
                state
                stateReason
                repository { name owner { login } }
              }
            }
            commits(last: 1) {
              totalCount
              nodes {
                commit {
                  oid
                  committedDate
                  statusCheckRollup {
                    state
                  }
                }
              }
            }
            timelineItems(last: 1, itemTypes: [
              ISSUE_COMMENT,
              PULL_REQUEST_COMMIT,
              PULL_REQUEST_REVIEW,
              RENAMED_TITLE_EVENT,
              HEAD_REF_FORCE_PUSHED_EVENT,
              LABELED_EVENT,
              UNLABELED_EVENT,
              ASSIGNED_EVENT,
              UNASSIGNED_EVENT,
              REVIEW_REQUESTED_EVENT,
              REVIEW_REQUEST_REMOVED_EVENT,
              REVIEW_DISMISSED_EVENT,
              READY_FOR_REVIEW_EVENT,
              CONVERT_TO_DRAFT_EVENT,
              CROSS_REFERENCED_EVENT,
              CONNECTED_EVENT,
              DISCONNECTED_EVENT,
              REFERENCED_EVENT,
              CLOSED_EVENT,
              REOPENED_EVENT,
              MERGED_EVENT
            ]) {
              totalCount
              pageInfo { hasPreviousPage startCursor }
              nodes {
                __typename
                ... on IssueComment {
                  id
                  databaseId
                  body
                  bodyHTML
                  createdAt
                  lastEditedAt
                  authorAssociation
                  viewerCanUpdate
                  viewerCanDelete
                  author { login avatarUrl(size: 96) }
                  reactionGroups { content viewerHasReacted reactors { totalCount } }
                }
                ... on PullRequestCommit {
                  id
                  commit {
                    oid
                    abbreviatedOid
                    messageHeadline
                    committedDate
                    author { avatarUrl(size: 64) }
                    statusCheckRollup { state }
                  }
                }
                ... on PullRequestReview {
                  id
                  state
                  body
                  bodyHTML
                  createdAt
                  submittedAt
                  lastEditedAt
                  authorAssociation
                  author { login avatarUrl(size: 96) }
                  reactionGroups { content viewerHasReacted reactors { totalCount } }
                }
                ... on RenamedTitleEvent {
                  id
                  previousTitle
                  currentTitle
                  createdAt
                  actor { login }
                }
                ... on HeadRefForcePushedEvent {
                  id
                  createdAt
                  actor { login }
                  ref { name }
                  beforeCommit { abbreviatedOid }
                  afterCommit { abbreviatedOid }
                }
                ... on LabeledEvent {
                  id
                  createdAt
                  actor { login }
                  label { id name color }
                }
                ... on UnlabeledEvent {
                  id
                  createdAt
                  actor { login }
                  label { id name color }
                }
                ... on AssignedEvent {
                  id
                  createdAt
                  actor { login }
                  assignee { ... on User { login } ... on Bot { login } }
                }
                ... on UnassignedEvent {
                  id
                  createdAt
                  actor { login }
                  assignee { ... on User { login } ... on Bot { login } }
                }
                ... on ReviewRequestedEvent {
                  id
                  createdAt
                  actor { login }
                  requestedReviewer {
                    ... on User { login }
                    ... on Team { name slug }
                    ... on Bot { login }
                  }
                }
                ... on ReviewRequestRemovedEvent {
                  id
                  createdAt
                  actor { login }
                  requestedReviewer {
                    ... on User { login }
                    ... on Team { name slug }
                    ... on Bot { login }
                  }
                }
                ... on ReviewDismissedEvent {
                  id
                  createdAt
                  actor { login }
                  review { author { login } }
                }
                ... on ReadyForReviewEvent {
                  id
                  createdAt
                  actor { login }
                }
                ... on ConvertToDraftEvent {
                  id
                  createdAt
                  actor { login }
                }
                ... on CrossReferencedEvent {
                  id
                  createdAt
                  willCloseTarget
                  actor { login }
                  source {
                    __typename
                    ... on Issue {
                      number title state stateReason repository { name owner { login } }
                    }
                    ... on PullRequest {
                      number title state isDraft merged repository { name owner { login } }
                    }
                  }
                }
                ... on ConnectedEvent {
                  id
                  createdAt
                  actor { login }
                  subject {
                    __typename
                    ... on Issue {
                      number title state stateReason repository { name owner { login } }
                    }
                    ... on PullRequest {
                      number title state isDraft merged repository { name owner { login } }
                    }
                  }
                }
                ... on DisconnectedEvent {
                  id
                  createdAt
                  actor { login }
                  subject {
                    __typename
                    ... on Issue {
                      number title state stateReason repository { name owner { login } }
                    }
                    ... on PullRequest {
                      number title state isDraft merged repository { name owner { login } }
                    }
                  }
                }
                ... on ReferencedEvent {
                  id
                  createdAt
                  actor { login }
                  commit { oid abbreviatedOid messageHeadline }
                  commitRepository { name owner { login } }
                }
                ... on ClosedEvent {
                  id
                  createdAt
                  actor { login }
                }
                ... on ReopenedEvent {
                  id
                  createdAt
                  actor { login }
                }
                ... on MergedEvent {
                  id
                  createdAt
                  actor { login }
                }
              }
            }
          }
        }
      }
    }
    """

    static let earlierTimelineItemsQuery = """
    query EarlierTimelineItems($owner: String!, $name: String!, $number: Int!, $before: String!) {
      repository(owner: $owner, name: $name) {
        issueOrPullRequest(number: $number) {
          __typename
          ... on Issue {
            timelineItems(last: 60, before: $before, itemTypes: [
              ISSUE_COMMENT,
              RENAMED_TITLE_EVENT,
              LABELED_EVENT,
              UNLABELED_EVENT,
              ASSIGNED_EVENT,
              UNASSIGNED_EVENT,
              CROSS_REFERENCED_EVENT,
              CONNECTED_EVENT,
              DISCONNECTED_EVENT,
              REFERENCED_EVENT,
              CLOSED_EVENT,
              REOPENED_EVENT
            ]) {
              totalCount
              pageInfo { hasPreviousPage startCursor }
              nodes {
                __typename
                ... on IssueComment {
                  id databaseId body bodyHTML createdAt lastEditedAt authorAssociation viewerCanUpdate viewerCanDelete
                  author { login avatarUrl(size: 96) }
                  reactionGroups { content viewerHasReacted reactors { totalCount } }
                }
                ... on RenamedTitleEvent { id previousTitle currentTitle createdAt actor { login } }
                ... on LabeledEvent { id createdAt actor { login } label { id name color } }
                ... on UnlabeledEvent { id createdAt actor { login } label { id name color } }
                ... on AssignedEvent { id createdAt actor { login } assignee { ... on User { login } ... on Bot { login } } }
                ... on UnassignedEvent { id createdAt actor { login } assignee { ... on User { login } ... on Bot { login } } }
                ... on CrossReferencedEvent {
                  id createdAt willCloseTarget actor { login }
                  source {
                    __typename
                    ... on Issue { number title state stateReason repository { name owner { login } } }
                    ... on PullRequest { number title state isDraft merged repository { name owner { login } } }
                  }
                }
                ... on ConnectedEvent {
                  id createdAt actor { login }
                  subject {
                    __typename
                    ... on Issue { number title state stateReason repository { name owner { login } } }
                    ... on PullRequest { number title state isDraft merged repository { name owner { login } } }
                  }
                }
                ... on DisconnectedEvent {
                  id createdAt actor { login }
                  subject {
                    __typename
                    ... on Issue { number title state stateReason repository { name owner { login } } }
                    ... on PullRequest { number title state isDraft merged repository { name owner { login } } }
                  }
                }
                ... on ReferencedEvent {
                  id createdAt actor { login }
                  commit { oid abbreviatedOid messageHeadline }
                  commitRepository { name owner { login } }
                }
                ... on ClosedEvent { id createdAt actor { login } }
                ... on ReopenedEvent { id createdAt actor { login } }
              }
            }
          }
          ... on PullRequest {
            timelineItems(last: 60, before: $before, itemTypes: [
              ISSUE_COMMENT,
              PULL_REQUEST_COMMIT,
              PULL_REQUEST_REVIEW,
              RENAMED_TITLE_EVENT,
              HEAD_REF_FORCE_PUSHED_EVENT,
              LABELED_EVENT,
              UNLABELED_EVENT,
              ASSIGNED_EVENT,
              UNASSIGNED_EVENT,
              REVIEW_REQUESTED_EVENT,
              REVIEW_REQUEST_REMOVED_EVENT,
              REVIEW_DISMISSED_EVENT,
              READY_FOR_REVIEW_EVENT,
              CONVERT_TO_DRAFT_EVENT,
              CROSS_REFERENCED_EVENT,
              CONNECTED_EVENT,
              DISCONNECTED_EVENT,
              REFERENCED_EVENT,
              CLOSED_EVENT,
              REOPENED_EVENT,
              MERGED_EVENT
            ]) {
              totalCount
              pageInfo { hasPreviousPage startCursor }
              nodes {
                __typename
                ... on IssueComment {
                  id databaseId body bodyHTML createdAt lastEditedAt authorAssociation viewerCanUpdate viewerCanDelete
                  author { login avatarUrl(size: 96) }
                  reactionGroups { content viewerHasReacted reactors { totalCount } }
                }
                ... on PullRequestCommit {
                  id
                  commit {
                    oid abbreviatedOid messageHeadline committedDate
                    author { avatarUrl(size: 64) }
                    statusCheckRollup { state }
                  }
                }
                ... on PullRequestReview {
                  id state body bodyHTML createdAt submittedAt lastEditedAt authorAssociation
                  author { login avatarUrl(size: 96) }
                  reactionGroups { content viewerHasReacted reactors { totalCount } }
                }
                ... on RenamedTitleEvent { id previousTitle currentTitle createdAt actor { login } }
                ... on HeadRefForcePushedEvent {
                  id createdAt actor { login } ref { name }
                  beforeCommit { abbreviatedOid } afterCommit { abbreviatedOid }
                }
                ... on LabeledEvent { id createdAt actor { login } label { id name color } }
                ... on UnlabeledEvent { id createdAt actor { login } label { id name color } }
                ... on AssignedEvent { id createdAt actor { login } assignee { ... on User { login } ... on Bot { login } } }
                ... on UnassignedEvent { id createdAt actor { login } assignee { ... on User { login } ... on Bot { login } } }
                ... on ReviewRequestedEvent {
                  id createdAt actor { login }
                  requestedReviewer { ... on User { login } ... on Team { name slug } ... on Bot { login } }
                }
                ... on ReviewRequestRemovedEvent {
                  id createdAt actor { login }
                  requestedReviewer { ... on User { login } ... on Team { name slug } ... on Bot { login } }
                }
                ... on ReviewDismissedEvent { id createdAt actor { login } review { author { login } } }
                ... on ReadyForReviewEvent { id createdAt actor { login } }
                ... on ConvertToDraftEvent { id createdAt actor { login } }
                ... on CrossReferencedEvent {
                  id createdAt willCloseTarget actor { login }
                  source {
                    __typename
                    ... on Issue { number title state stateReason repository { name owner { login } } }
                    ... on PullRequest { number title state isDraft merged repository { name owner { login } } }
                  }
                }
                ... on ConnectedEvent {
                  id createdAt actor { login }
                  subject {
                    __typename
                    ... on Issue { number title state stateReason repository { name owner { login } } }
                    ... on PullRequest { number title state isDraft merged repository { name owner { login } } }
                  }
                }
                ... on DisconnectedEvent {
                  id createdAt actor { login }
                  subject {
                    __typename
                    ... on Issue { number title state stateReason repository { name owner { login } } }
                    ... on PullRequest { number title state isDraft merged repository { name owner { login } } }
                  }
                }
                ... on ReferencedEvent {
                  id createdAt actor { login }
                  commit { oid abbreviatedOid messageHeadline }
                  commitRepository { name owner { login } }
                }
                ... on ClosedEvent { id createdAt actor { login } }
                ... on ReopenedEvent { id createdAt actor { login } }
                ... on MergedEvent { id createdAt actor { login } }
              }
            }
          }
        }
      }
    }
    """

    /// Rich GraphQL recent interactions query reproducing `HomeRecentActivityFragment` (`Ảnh 6`):
    /// Fetches exact `totalCommentsCount` (including reviews & inline review comments) and viewer-relevant
    /// timeline events (`You received a review`, `You created`, `You commented`, `Your review was requested`, `You were assigned`, `You reopened`).
    static let searchRecentInteractionsRichQuery = """
    query SearchRecentInteractionsRich($query: String!, $first: Int!) {
      search(type: ISSUE, query: $query, first: $first) {
        nodes {
          __typename
          ... on Issue {
            id
            number
            title
            state
            stateReason
            createdAt
            updatedAt
            author { login }
            comments { totalCount }
            repository { name owner { login } }
            assignees(first: 10) { nodes { login } }
            timelineItems(last: 12, itemTypes: [ISSUE_COMMENT, ASSIGNED_EVENT, REOPENED_EVENT, CLOSED_EVENT]) {
              nodes {
                __typename
                ... on IssueComment { createdAt lastEditedAt author { login } }
                ... on AssignedEvent { createdAt assignee { ... on User { login } } }
                ... on ReopenedEvent { createdAt actor { login } }
                ... on ClosedEvent { createdAt actor { login } }
              }
            }
          }
          ... on PullRequest {
            id
            number
            title
            state
            isDraft
            merged
            createdAt
            updatedAt
            mergedAt
            author { login }
            totalCommentsCount
            repository { name owner { login } }
            assignees(first: 10) { nodes { login } }
            reviewRequests(first: 10) {
              nodes {
                requestedReviewer { ... on User { login } }
              }
            }
            reviews(last: 10) {
              nodes {
                state
                submittedAt
                author { login }
              }
            }
            timelineItems(last: 12, itemTypes: [ISSUE_COMMENT, PULL_REQUEST_REVIEW, REVIEW_REQUESTED_EVENT, ASSIGNED_EVENT, REOPENED_EVENT, CLOSED_EVENT, MERGED_EVENT]) {
              nodes {
                __typename
                ... on IssueComment { createdAt lastEditedAt author { login } }
                ... on PullRequestReview { state submittedAt createdAt author { login } }
                ... on ReviewRequestedEvent { createdAt requestedReviewer { ... on User { login } } }
                ... on AssignedEvent { createdAt assignee { ... on User { login } } }
                ... on ReopenedEvent { createdAt actor { login } }
                ... on ClosedEvent { createdAt actor { login } }
                ... on MergedEvent { createdAt actor { login } }
              }
            }
          }
        }
      }
    }
    """

    static let markFileAsViewedMutation = """
    mutation MarkFileAsViewed($pullRequestId: ID!, $path: String!) {
      markFileAsViewed(input: { pullRequestId: $pullRequestId, path: $path }) {
        clientMutationId
      }
    }
    """

    static let unmarkFileAsViewedMutation = """
    mutation UnmarkFileAsViewed($pullRequestId: ID!, $path: String!) {
      unmarkFileAsViewed(input: { pullRequestId: $pullRequestId, path: $path }) {
        clientMutationId
      }
    }
    """

    static let resolveReviewThreadMutation = """
    mutation ResolveReviewThread($threadId: ID!) {
      resolveReviewThread(input: { threadId: $threadId }) {
        thread { id isResolved }
      }
    }
    """

    static let unresolveReviewThreadMutation = """
    mutation UnresolveReviewThread($threadId: ID!) {
      unresolveReviewThread(input: { threadId: $threadId }) {
        thread { id isResolved }
      }
    }
    """

    static let replyToReviewThreadMutation = """
    mutation ReplyReviewThread($pullRequestId: ID!, $threadId: ID!, $body: String!) {
      addPullRequestReviewThreadReply(input: { pullRequestId: $pullRequestId, pullRequestReviewThreadId: $threadId, body: $body }) {
        comment {
          id
          databaseId
          body
          bodyHTML
          diffHunk
          createdAt
          authorAssociation
          viewerCanUpdate
          viewerCanDelete
          author { login avatarUrl(size: 96) }
        }
      }
    }
    """

    static let markPRReadyForReviewMutation = """
    mutation MarkPRReady($pullRequestId: ID!) {
      markPullRequestReadyForReview(input: { pullRequestId: $pullRequestId }) {
        pullRequest { isDraft }
      }
    }
    """

    static let convertPRToDraftMutation = """
    mutation ConvertPRToDraft($pullRequestId: ID!) {
      convertPullRequestToDraft(input: { pullRequestId: $pullRequestId }) {
        pullRequest { isDraft }
      }
    }
    """

    static let updateSubscriptionMutation = """
    mutation UpdateSubscription($subscribableId: ID!, $state: SubscriptionState!) {
      updateSubscription(input: { subscribableId: $subscribableId, state: $state }) {
        subscribable { viewerSubscription }
      }
    }
    """

    static let viewerTopRepositoriesForFavoritesQuery = """
    query ViewerTopRepositories($first: Int!) {
      viewer {
        topRepositories(first: $first, orderBy: { field: PUSHED_AT, direction: DESC }) {
          nodes {
            id
            databaseId
            name
            description
            stargazerCount
            forkCount
            isPrivate
            isFork
            isArchived
            viewerHasStarred
            updatedAt
            defaultBranchRef { name }
            primaryLanguage { name color }
            owner { __typename login avatarUrl(size: 128) }
          }
        }
      }
    }
    """

    static let addReactionMutation = """
    mutation AddReaction($subjectId: ID!, $content: ReactionContent!) {
      addReaction(input: { subjectId: $subjectId, content: $content }) {
        subject {
          reactionGroups { content viewerHasReacted reactors { totalCount } }
        }
      }
    }
    """

    static let removeReactionMutation = """
    mutation RemoveReaction($subjectId: ID!, $content: ReactionContent!) {
      removeReaction(input: { subjectId: $subjectId, content: $content }) {
        subject {
          reactionGroups { content viewerHasReacted reactors { totalCount } }
        }
      }
    }
    """

    static let followersRichQuery = """
    query FollowersRich($login: String!, $first: Int!) {
      user(login: $login) {
        followers(first: $first) {
          nodes {
            login
            name
            pronouns
            avatarUrl(size: 160)
            bio
            location
            websiteUrl
            viewerIsFollowing
            isViewer
            repositories(ownerAffiliations: [OWNER], privacy: PUBLIC) { totalCount }
            starredRepositories { totalCount }
          }
        }
      }
    }
    """

    static let followingRichQuery = """
    query FollowingRich($login: String!, $first: Int!) {
      user(login: $login) {
        following(first: $first) {
          nodes {
            login
            name
            pronouns
            avatarUrl(size: 160)
            bio
            location
            websiteUrl
            viewerIsFollowing
            isViewer
            repositories(ownerAffiliations: [OWNER], privacy: PUBLIC) { totalCount }
            starredRepositories { totalCount }
          }
        }
      }
    }
    """

    static let discussionsSearchQuery = """
    query SearchDiscussions($query: String!, $first: Int!) {
      search(type: DISCUSSION, query: $query, first: $first) {
        nodes {
          ... on Discussion {
            id
            number
            title
            body
            bodyHTML
            upvoteCount
            viewerHasUpvoted
            createdAt
            updatedAt
            answer { id }
            comments { totalCount }
            category { name emoji }
            author { login avatarUrl(size: 96) }
            repository { name owner { login } }
          }
        }
      }
    }
    """

    static let discussionDetailQuery = """
    query DiscussionDetail($owner: String!, $name: String!, $number: Int!) {
      repository(owner: $owner, name: $name) {
        discussion(number: $number) {
          id
          number
          title
          body
          bodyHTML
          upvoteCount
          viewerHasUpvoted
          createdAt
          updatedAt
          answer { id }
          category { name emoji }
          author { login avatarUrl(size: 96) }
          comments(first: 40) {
            totalCount
            nodes {
              id
              body
              bodyHTML
              createdAt
              isAnswer
              upvoteCount
              author { login avatarUrl(size: 96) }
            }
          }
        }
      }
    }
    """

    static let addDiscussionCommentMutation = """
    mutation AddDiscussionComment($discussionId: ID!, $body: String!) {
      addDiscussionComment(input: { discussionId: $discussionId, body: $body }) {
        comment {
          id
          body
          bodyHTML
          createdAt
          isAnswer
          upvoteCount
          author { login avatarUrl(size: 96) }
        }
      }
    }
    """

    static let userListsQuery = """
    query UserLists($login: String!) {
      user(login: $login) {
        lists(first: 30) {
          nodes {
            id
            slug
            name
            description
            isPrivate
            items { totalCount }
          }
        }
      }
    }
    """

    static let createUserListMutation = """
    mutation CreateUserList($name: String!, $description: String, $isPrivate: Boolean!) {
      createUserList(input: { name: $name, description: $description, isPrivate: $isPrivate }) {
        list {
          id
          slug
          name
          description
          isPrivate
          items { totalCount }
        }
      }
    }
    """

    static let changeUserStatusMutation = """
    mutation ChangeUserStatus($emoji: String, $message: String, $limitedAvailability: Boolean!) {
      changeUserStatus(input: { emoji: $emoji, message: $message, limitedAvailability: $limitedAvailability }) {
        status {
          emoji
          emojiHTML
          message
          indicatesLimitedAvailability
        }
      }
    }
    """

    static let clearUserStatusMutation = """
    mutation ClearUserStatus {
      changeUserStatus(input: { emoji: null, expiresAt: null, limitedAvailability: false, message: null, organizationId: null }) {
        status {
          emoji
          emojiHTML
          message
          indicatesLimitedAvailability
        }
      }
    }
    """

    static let addUpvoteMutation = """
    mutation AddUpvote($subjectId: ID!) {
      addUpvote(input: { subjectId: $subjectId }) {
        subject { upvoteCount }
      }
    }
    """

    static let removeUpvoteMutation = """
    mutation RemoveUpvote($subjectId: ID!) {
      removeUpvote(input: { subjectId: $subjectId }) {
        subject { upvoteCount }
      }
    }
    """

    static let mergePullRequestMutation = """
    mutation MergePullRequest($pullRequestId: ID!, $mergeMethod: PullRequestMergeMethod!, $commitHeadline: String, $commitBody: String) {
      mergePullRequest(input: {
        pullRequestId: $pullRequestId,
        mergeMethod: $mergeMethod,
        commitHeadline: $commitHeadline,
        commitBody: $commitBody
      }) {
        pullRequest {
          id
          merged
          state
        }
      }
    }
    """
}
