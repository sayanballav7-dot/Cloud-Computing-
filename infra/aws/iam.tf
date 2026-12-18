# --- EC2 instance role: least privilege for pulling images and running CodeDeploy ---
resource "aws_iam_role" "app" {
  name = "${local.name}-app-ec2"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "app_ecr" {
  role       = aws_iam_role.app.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
}

resource "aws_iam_role_policy_attachment" "app_ssm" {
  role       = aws_iam_role.app.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore" # shell via Session Manager, no SSH keys
}

resource "aws_iam_role_policy" "app_artifacts" {
  name = "read-codedeploy-artifacts"
  role = aws_iam_role.app.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["s3:GetObject", "s3:GetObjectVersion", "s3:ListBucket"]
      Resource = [aws_s3_bucket.artifacts.arn, "${aws_s3_bucket.artifacts.arn}/*"]
    }]
  })
}

resource "aws_iam_instance_profile" "app" {
  name = "${local.name}-app-ec2"
  role = aws_iam_role.app.name
}

# --- CodeDeploy service role ---
resource "aws_iam_role" "codedeploy" {
  name = "${local.name}-codedeploy"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "codedeploy.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "codedeploy" {
  role       = aws_iam_role.codedeploy.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSCodeDeployRole"
}

# --- CI/CD deployer user: what Jenkins (or Azure Pipelines) uses ---
# It can push images, upload revisions, start CodeDeploy, run SAM/CloudFormation
# and run Terraform for this project. Create its access key in the console
# (IAM -> Users -> hybrid-dev-cicd -> Create access key) and store it ONLY in
# the CI tool's credential store.
resource "aws_iam_user" "cicd" {
  name = "${local.name}-cicd"
}

resource "aws_iam_user_policy_attachment" "cicd_power" {
  user       = aws_iam_user.cicd.name
  policy_arn = "arn:aws:iam::aws:policy/PowerUserAccess"
}

resource "aws_iam_user_policy" "cicd_iam" {
  name = "terraform-and-sam-iam"
  user = aws_iam_user.cicd.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid    = "ManageProjectRolesOnly"
      Effect = "Allow"
      Action = [
        "iam:GetRole", "iam:CreateRole", "iam:DeleteRole", "iam:TagRole", "iam:UntagRole",
        "iam:PassRole", "iam:AttachRolePolicy", "iam:DetachRolePolicy",
        "iam:PutRolePolicy", "iam:DeleteRolePolicy", "iam:GetRolePolicy",
        "iam:ListRolePolicies", "iam:ListAttachedRolePolicies", "iam:ListInstanceProfilesForRole",
        "iam:GetInstanceProfile", "iam:CreateInstanceProfile", "iam:DeleteInstanceProfile",
        "iam:AddRoleToInstanceProfile", "iam:RemoveRoleFromInstanceProfile",
        "iam:GetUser", "iam:GetUserPolicy", "iam:ListAttachedUserPolicies", "iam:ListUserPolicies",
        "iam:ListAccessKeys", "iam:ListGroupsForUser", "iam:TagUser",
      ]
      Resource = [
        "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/${var.project}-*",
        "arn:aws:iam::${data.aws_caller_identity.current.account_id}:instance-profile/${var.project}-*",
        "arn:aws:iam::${data.aws_caller_identity.current.account_id}:user/${var.project}-*",
      ]
    }]
  })
}
