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
          message
          indicatesLimitedAvailability
        }
        socialAccounts(first: 10) {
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
              viewerHasStarred
              homepageUrl
              openGraphImageUrl
              updatedAt
              defaultBranchRef { name }
              primaryLanguage { name color }
              owner { login avatarUrl(size: 128) }
            }
          }
        }
        contributionsCollection {
          contributionCalendar {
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

    static let discussionsSearchQuery = """
    query SearchDiscussions($query: String!, $first: Int!) {
      search(type: DISCUSSION, query: $query, first: $first) {
        nodes {
          ... on Discussion {
            id
            number
            title
            body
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
}
