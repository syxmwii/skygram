import AccountContext
import SGSimpleSettings

/// DesignStyle posts the change observed by updatedPresentationData.
func skygramApplyDesignStyle(_ style: DesignStyle, context: AccountContext, completion: (() -> Void)? = nil) {
    DesignStyle.select(style)
    completion?()
}
