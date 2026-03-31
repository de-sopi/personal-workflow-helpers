# push current changes, automatically create new remote branch if not exists
push() {
  branch_name=$(git rev-parse --abbrev-ref HEAD)
  echo "$branch_name"
  if [  "$(git status | grep origin)" ]; then
    git push
  else
    echo "Remote branch '$branch_name' does not exist. Creating it..."
    git push --set-upstream origin "$branch_name"
  fi
}

# cherry pick but automatically handle picking merge commits
pick() {
  if [ -z "$1" ]; then
    echo "Error: Please provide a commit hash."
    return 1
  fi
  git fetch
  commit_id=$1

  if [ $(git show -s --pretty=%p "$commit_id" | wc -w) -gt 1 ]; then
    git cherry-pick "$commit_id" -m 1
  else
    git cherry-pick "$commit_id"
  fi
}

# switch to a branch (local if exists, else search remote) based on a substring (e.g. jira ticket)
switch() {
  if [ -z "$1" ]; then
    echo "Usage: switch <branch_name>"
    return 1
  fi

  local SEARCH_BRANCH=$(echo "$1" | xargs)

  if [[ "$SEARCH_BRANCH" == "main" ]]; then
    git switch main
    return 0
  fi

  if [[ "$SEARCH_BRANCH" == "back" ]]; then
    git switch -
    return 0
  fi

  local BRANCH_NAME=$(select_branch "$SEARCH_BRANCH") # search branch by substring
  [[ $? -ne 0 ]] && return 1

  # If no match, create new branch
  if [ -z "$BRANCH_NAME" ]; then
    echo "No branches found matching '$SEARCH_BRANCH'. Create new branch"
    git switch -c "$SEARCH_BRANCH"
    return 0
  fi

  echo "Switching to branch: $BRANCH_NAME"
  git switch "$BRANCH_NAME"
}

# create new worktree
# - check if branch exists by searching with substring
# - copy gitignored files from main
# - open new worktree in separate window of editor (zed)
new_worktree(){
  if [ -z "$1" ]; then
    echo "Usage: new_worktree <branch_name>"
    return 1
  fi
  
  local SEARCH_BRANCH=$(echo "$1" | xargs)
  local PROJECT_ROOT=$(git rev-parse --git-common-dir)
  local BRANCH_NAME=$(select_branch "$SEARCH_BRANCH") # search branch by substring
  [[ $? -ne 0 ]] && return 1
  
# If no match, create new branch
  if [ -z "$BRANCH_NAME" ]; then
    local WORKTREE_PATH="$PROJECT_ROOT/${SEARCH_BRANCH//\//-}" # change feature/XXX-1111 to feature-XXX
    # No existing branch found — offer to create a new one
    echo -n "No branches found matching '$SEARCH_BRANCH'. Creating new branch and worktree"
    git worktree add -b "$SEARCH_BRANCH" "$WORKTREE_PATH"
    prepare_worktree "$WORKTREE_PATH"
    zed "$WORKTREE_PATH"
    return 0
  fi
  
  local WORKTREE_PATH="$PROJECT_ROOT/${BRANCH_NAME//\//-}" # change feature/XXX-1111 to feature-XXX
  
  # Check if a worktree for this branch already exists
  if git worktree list | grep -q "$WORKTREE_PATH"; then
    echo "Worktree for '$BRANCH_NAME' already exists at: $WORKTREE_PATH"
    return 1
  fi
  
  echo "Adding worktree for branch '$BRANCH_NAME' at: $WORKTREE_PATH"

  git fetch origin
  git worktree add --track -b "$BRANCH_NAME" "$WORKTREE_PATH" "origin/$BRANCH_NAME"
  prepare_worktree "$WORKTREE_PATH"
  zed "$WORKTREE_PATH"
  return 0
}

# copy gitignored files from main to worktree directory
# requires all applicable files to be in the GITIGNORED_FILES_FOR_WORKTREES env variable
# e.g. GITIGNORED_FILES_FOR_WORKTREES=("path/file0" "path/file1")
prepare_worktree(){
  if [ -z "$1" ]; then
    echo "Usage: prepre_worktree(<worktree_directory>)"
    return 1
  fi
  
  local WORKTREE_DIR=$(echo "$1" | xargs)
  local PROJECT_ROOT=$(git rev-parse --show-toplevel)
  for entry in "${GITIGNORED_FILES_FOR_WORKTREES[@]}"; do
   /bin/cp $PROJECT_ROOT/$entry $WORKTREE_DIR/$entry
  done
  return 0
}

# remove worktree and delete respective branch locally
remove_worktree() { 
  local CURRENT_DIR=$(pwd)
  local PROJECT_ROOT=$(git rev-parse --git-common-dir)
  local BRANCH_NAME=$(git branch --show-current)
  
  if [[ "$BRANCH_NAME" == "main" ]]; then
    echo "let's not remove main, ok?"
    return 0
  fi
  
  local WORKTREE_DIR="$PROJECT_ROOT/${BRANCH_NAME//\//-}" # replace / with - in branch name to not create nested worktree directories

  # Get the relative path from the worktree root so we can cd to the same place in main  
  local RELATIVE_PATH=${CURRENT_DIR#$PROJECT_ROOT}

  echo "Removing worktree for branch '$BRANCH_NAME' at: $PROJECT_ROOT"
  cd "$PROJECT_ROOT"
  git worktree remove --force "$WORKTREE_DIR"
  git branch -D "$BRANCH_NAME"
}



# helper function to get branch by searching for a substring (e.g. the jira ticket)
select_branch() {
  local SEARCH_BRANCH="$1" # search term

  # Search local branches
  local BRANCHES=$(git branch --list "*$SEARCH_BRANCH*" | sed 's/^..//')

  # Fall back to remote branches if nothing found locally
  if [ -z "$BRANCHES" ]; then
    git fetch
    BRANCHES=$(git branch -r --list "*$SEARCH_BRANCH*" | sed 's|remotes/||g' | sed 's/^..//' | sed 's|^origin/||')
    if [ -z "$BRANCHES" ]; then
      echo "No branches found matching '$SEARCH_BRANCH'." >&2
      return 1
    fi
  fi

  BRANCHES=$(echo "$BRANCHES" | xargs -n1)
  local BRANCH_COUNT=$(echo "$BRANCHES" | wc -l)

  # Single match — return it directly
  if [[ "$BRANCH_COUNT" -eq 1 ]]; then
    echo "$BRANCHES" | awk '{print $1}'
    return 0
  fi

  # Multiple matches — prompt user to pick
  echo "Multiple branches found:" >&2
  echo "$BRANCHES" | nl -w2 -s'. ' >&2
  echo -n "Enter the number of the branch to switch to: " >&2
  read BRANCH_NUMBER

  local BRANCH_NAME=$(echo "$BRANCHES" | sed -n "${BRANCH_NUMBER}p")
  if [ -z "$BRANCH_NAME" ]; then
    echo "Invalid selection. Exiting." >&2
    return 1
  fi
  echo "$BRANCH_NAME"
}
